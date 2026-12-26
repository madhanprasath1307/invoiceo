import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:invoiceo/common/app_config.dart';
import 'package:invoiceo/providers/app_config_provider.dart';

/// The launch price of Invoiceo Pro and its last day.
class ProOffer {
  const ProOffer({required this.price, required this.regular, required this.until});

  /// As it is shown, e.g. "₹99" and "₹2,999".
  final String price;
  final String regular;

  /// The last day of [price] (year, month and day only).
  final DateTime until;

  /// On until the end of [until] in India, wherever the computer is.
  bool isOn([DateTime? now]) {
    final ends = DateTime.utc(until.year, until.month, until.day + 1)
        .subtract(const Duration(hours: 5, minutes: 30));
    return (now ?? DateTime.now()).toUtc().isBefore(ends);
  }

  static final _money = RegExp(r'^₹[0-9][0-9,]{0,8}$');
  static final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Null unless every part looks right: this text is shown on the screen.
  static ProOffer? parse(String text) {
    try {
      final data = jsonDecode(text) as Map<String, dynamic>;
      final price = data['price'], regular = data['regular'], until = data['until'];
      if (price is! String || !_money.hasMatch(price)) return null;
      if (regular is! String || !_money.hasMatch(regular)) return null;
      if (until is! String || !_day.hasMatch(until)) return null;
      final day = DateTime.parse(until);
      if (day.toIso8601String().substring(0, 10) != until) return null; // 2027-02-31
      return ProOffer(price: price, regular: regular, until: day);
    } catch (_) {
      return null;
    }
  }
}

/// Tells people about Invoiceo Pro inside the free app: three pages in the
/// menu (Suppliers, Purchases, Expenses), a card in Software Info, and one window,
/// at most once a day until "Don't show again" is ticked.
///
/// Everything here is kept per computer, so it is the same for every company.
class ProOfferService {
  static const _shownKey = 'pro_offer_shown'; // the day the window last opened
  static const _stoppedKey = 'pro_offer_stopped'; // "Don't show again"
  static const _menuHiddenKey = 'pro_menu_hidden';
  static const _offerKey = 'pro_offer';
  static const _readKey = 'pro_offer_read';

  static const buyUrl = '${AppConfig.website}buy.html';
  static const moreUrl = '${AppConfig.website}pro.html';
  static const _offerUrl = '${AppConfig.website}pro-offer.json';

  /// Used until the website's file has been read once.
  static final builtIn =
      ProOffer(price: '₹99', regular: '₹2,999', until: DateTime(2027, 1, 3));

  /// Tests and pictures: show it on any system, and read the offer from here.
  @visibleForTesting
  static bool? platformOverride;
  @visibleForTesting
  static Future<String?> Function()? readOverride;

  /// Pro runs on Windows only. `--dart-define=SHOW_PRO=true` shows it on the
  /// developer's own computer.
  static bool get _platformOk =>
      platformOverride ??
      (Platform.isWindows || const bool.fromEnvironment('SHOW_PRO'));

  /// Never in the cloud edition, nor in a customer's own build: those have the
  /// update check off, and this goes with it.
  static bool isAvailable(AppEditionConfig config) =>
      config.enableUpdateCheck && !config.isCloud && _platformOk;

  static Future<bool> isMenuHidden() async =>
      (await SharedPreferences.getInstance()).getBool(_menuHiddenKey) ?? false;

  static Future<void> setMenuHidden(bool hidden) async =>
      (await SharedPreferences.getInstance()).setBool(_menuHiddenKey, hidden);

  /// Whether the window may open now: once a day, unless it was stopped.
  static Future<bool> isWindowDue() async {
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_stoppedKey) ?? false) &&
        prefs.getString(_shownKey) != _today;
  }

  static Future<void> markShown() async =>
      (await SharedPreferences.getInstance()).setString(_shownKey, _today);

  /// "Don't show again" in the window.
  static Future<void> setWindowStopped(bool stopped) async =>
      (await SharedPreferences.getInstance()).setBool(_stoppedKey, stopped);

  static String get _today => DateTime.now().toIso8601String().substring(0, 10);

  /// The running offer, or null when it is over (then no price is shown).
  ///
  /// Reads a small public file on invoiceo.in, at most once a day and only
  /// when a Pro page or the window is about to show. Nothing about the user or
  /// the shop is sent. Offline, the last known offer is used.
  static Future<ProOffer?> current() async {
    ProOffer offer = builtIn;
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_offerKey);
      if (saved != null) offer = ProOffer.parse(saved) ?? offer;
      final today = _today;
      if (prefs.getString(_readKey) != today) {
        final text = await _read();
        final fresh = text == null ? null : ProOffer.parse(text);
        if (fresh != null) {
          offer = fresh;
          await prefs.setString(_offerKey, text!);
          await prefs.setString(_readKey, today);
        }
      }
    } catch (_) {
      // Never disturb the app over an offer.
    }
    return offer.isOn() ? offer : null;
  }

  static Future<String?> _read() async {
    final override = readOverride;
    if (override != null) return override();
    try {
      final response = await http
          .get(Uri.parse(_offerUrl))
          .timeout(const Duration(seconds: 5));
      return response.statusCode == 200
          ? utf8.decode(response.bodyBytes)
          : null;
    } catch (_) {
      return null; // offline: try again next time
    }
  }
}
