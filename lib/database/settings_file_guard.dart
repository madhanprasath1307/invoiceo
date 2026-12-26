import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps the app able to open when its small settings file is damaged.
///
/// On Windows and Linux the computer's own settings (the list of companies,
/// automatic backup, the installation id) are one JSON file. A power cut while
/// it is written can leave it empty or half written. It is read before the
/// first screen, so a damaged file used to close the app at every start.
///
/// Bills are never in this file: they are in the .db files, which are not
/// touched here.
class SettingsFileGuard {
  SettingsFileGuard._();

  static const fileName = 'shared_preferences.json';
  static const copyName = 'shared_preferences_copy.json';
  static const _noticeKey = 'settings_were_reset';

  /// Called once at start-up, before anything reads the settings. True when
  /// the file was damaged and has been replaced.
  static Future<bool> runAtStartup() async {
    if (!Platform.isWindows && !Platform.isLinux) return false;
    try {
      return check(await getApplicationSupportDirectory());
    } catch (e) {
      if (kDebugMode) debugPrint('Settings file check skipped: $e');
      return false;
    }
  }

  /// A good file: a copy of it is kept for the day it breaks. A damaged one:
  /// it is renamed (never deleted) and the copy takes its place; without a
  /// copy the settings start again, and [takeResetNotice] says so once.
  static bool check(Directory dir) {
    final file = File(p.join(dir.path, fileName));
    if (!file.existsSync()) return false;
    final copy = File(p.join(dir.path, copyName));

    final good = _read(file);
    if (good != null) {
      try {
        _write(copy, _withoutSignIn(good));
      } catch (e) {
        // No copy this time (disk full, no permission): the app still opens.
        if (kDebugMode) debugPrint('Settings copy skipped: $e');
      }
      return false;
    }

    final now = DateTime.now();
    final stamp = now.toIso8601String().split('.').first.replaceAll(':', '-');
    file.renameSync(
        p.join(dir.path, 'shared_preferences_damaged_$stamp.json'));
    final saved = copy.existsSync() ? _read(copy) : null;
    _write(file, saved ?? {'flutter.$_noticeKey': true});
    return true;
  }

  /// True once after the settings had to start again.
  static Future<bool> takeResetNotice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool(_noticeKey) ?? false)) return false;
      await prefs.remove(_noticeKey);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// The settings in [file], or null when they cannot be read. An empty file
  /// is damage too: the app never writes one.
  static Map<String, dynamic>? _read(File file) {
    try {
      final data = jsonDecode(utf8.decode(file.readAsBytesSync()));
      return data is Map<String, dynamic> ? data : null;
    } on FormatException {
      return null;
    }
  }

  /// A saved sign-in is not kept in the copy: an old one must not sign
  /// anybody in after a Logout.
  static Map<String, dynamic> _withoutSignIn(Map<String, dynamic> data) => {
        for (final e in data.entries)
          if (!e.key.startsWith('flutter.session_')) e.key: e.value,
      };

  /// Written beside the target first, then renamed, so a power cut here
  /// cannot leave a half-written file.
  static void _write(File target, Map<String, dynamic> data) {
    final part = File('${target.path}.part')
      ..writeAsStringSync(jsonEncode(data), flush: true);
    part.renameSync(target.path);
  }
}
