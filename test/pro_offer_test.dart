// Invoiceo Pro inside the free app: the offer (price and last day), who sees
// it, the window that opens once, the three pages in the menu, and hiding them.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/customer_service.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/invoice_service.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/layouts/ui_layout.dart';
import 'package:invoiceo/models/customer.dart';
import 'package:invoiceo/models/invoice.dart';
import 'package:invoiceo/models/user.dart';
import 'package:invoiceo/providers/app_config_provider.dart';
import 'package:invoiceo/providers/sqlite_repository_overrides.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_company_info_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_installation_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_invoice_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_payment_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_settings_repository.dart';
import 'package:invoiceo/screens/dashboard_screen.dart';
import 'package:invoiceo/screens/settings/app_info_screen.dart';
import 'package:invoiceo/services/backend_services.dart';
import 'package:invoiceo/services/pro_offer_service.dart';
import 'package:invoiceo/widgets/pro_highlights_card.dart';
import 'package:invoiceo/widgets/pro_offer_dialog.dart';
import 'package:invoiceo/widgets/pro_style.dart';

class _FakeLauncher extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  final opened = <String>[];
  @override
  get linkDelegate => null;
  @override
  Future<bool> canLaunch(String url) async => true;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

String _file(DateTime until, {String price = '₹149'}) =>
    '{"price":"$price","regular":"₹2,999","until":"${until.toIso8601String().substring(0, 10)}"}';

AppEditionConfig _config({bool updates = true, bool cloud = false}) => AppEditionConfig(
    name: 'x', version: 'v1', developer: '', supportEmail: '', website: '', license: '',
    description: '', additionalNote: '', thankYouNote: '',
    enableUpdateCheck: updates, isCloud: cloud);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late _FakeLauncher launcher;
  var dbCounter = 0;
  var reads = 0;
  final later = DateTime.now().add(const Duration(days: 20));

  setUpAll(() async {
    // The window's real fonts: the test font is much wider than any of them.
    for (final (family, file) in [
      ('Fraunces', 'Fraunces-Latin'), ('Manrope', 'Manrope-Latin'),
      ('ManropeExt', 'Manrope-LatinExt'), ('NotoSansTamil', 'NotoSansTamil-Bold'),
      ('NotoSansDevanagari', 'NotoSansDevanagari-Bold'),
    ]) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytesSync();
      await (FontLoader(family)..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
    }
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    BackendServices.configure(
      settings: SqliteSettingsRepository(),
      companyInfo: SqliteCompanyInfoRepository(),
      invoices: SqliteInvoiceRepository(),
      payments: SqlitePaymentRepository(),
      installation: SqliteInstallationRepository(),
    );
    tmp = Directory.systemTemp.createTempSync('invoiceo_pro_offer');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tmp.path);
  });
  tearDownAll(() async {
    await DatabaseHelper().close();
    tmp.deleteSync(recursive: true);
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    reads = 0;
    ProOfferService.platformOverride = true;
    ProOfferService.readOverride = () async {
      reads++;
      return _file(later);
    };
  });
  tearDown(() {
    ProOfferService.platformOverride = null;
    ProOfferService.readOverride = null;
  });

  group('the offer', () {
    test('ends at midnight in India after its last day', () {
      final offer = ProOffer.parse(_file(DateTime(2027, 1, 3)))!;
      expect(offer.isOn(DateTime.utc(2027, 1, 3, 18, 29)), isTrue); // 11:59 pm
      expect(offer.isOn(DateTime.utc(2027, 1, 3, 18, 30)), isFalse); // midnight
    });

    test('text that does not look right is not shown', () {
      expect(ProOffer.parse(_file(DateTime(2027, 1, 3)))!.price, '₹149');
      for (final bad in [
        '', '[]', '{}', '<html>', 'null',
        '{"price":99,"regular":"₹2,999","until":"2027-01-03"}',
        '{"price":"Free money","regular":"₹2,999","until":"2027-01-03"}',
        '{"price":"₹99","regular":"₹2,999 http://x","until":"2027-01-03"}',
        '{"price":"₹99","regular":"₹2,999","until":"soon"}',
        '{"price":"₹99","regular":"₹2,999","until":"2027-02-31"}',
        '{"price":"₹99","regular":"₹2,999"}',
      ]) {
        expect(ProOffer.parse(bad), isNull, reason: bad);
      }
    });

    test('is read once a day, and kept for when there is no internet', () async {
      expect((await ProOfferService.current())!.price, '₹149');
      expect((await ProOfferService.current())!.price, '₹149');
      expect(reads, 1);
      ProOfferService.readOverride = () async => null;
      await (await SharedPreferences.getInstance()).setString('pro_offer_read', '2026-01-01');
      expect((await ProOfferService.current())!.price, '₹149');
    });

    test('never read: the built-in one, while it lasts', () async {
      ProOfferService.readOverride = () async => null;
      expect(ProOfferService.builtIn.price, '₹99');
      expect(ProOfferService.builtIn.until, DateTime(2027, 1, 3));
      final on = ProOfferService.builtIn.isOn();
      expect(await ProOfferService.current(), on ? isNotNull : isNull);
    });

    test('over: no price at all', () async {
      ProOfferService.readOverride = () async => _file(DateTime(2026, 1, 1));
      expect(await ProOfferService.current(), isNull);
    });

    test('not in customer builds, the cloud edition, or where Pro does not run', () {
      expect(ProOfferService.isAvailable(_config()), isTrue);
      expect(ProOfferService.isAvailable(_config(updates: false)), isFalse);
      expect(ProOfferService.isAvailable(_config(cloud: true)), isFalse);
      ProOfferService.platformOverride = null;
      expect(ProOfferService.isAvailable(_config()), Platform.isWindows);
    });
  });

  // ── in the app ────────────────────────────────────────────────────────────
  Future<void> settle(WidgetTester tester, [int rounds = 14]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show(WidgetTester tester,
      {String role = 'admin', String? locale, AppEditionConfig? config}) async {
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        ...sqliteRepositoryOverrides,
        if (config != null) appEditionConfigProvider.overrideWithValue(config),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale == null ? null : Locale(locale),
        home: DashboardScreen(
            User(id: 'u1', username: 'asha', password: 'x', userType: role)),
      ),
    ));
    await settle(tester);
  }

  /// A shop with [bills] invoices.
  Future<void> openApp(WidgetTester tester,
      {String role = 'admin', int bills = 1, String? locale, AppEditionConfig? config,
      UiLayout layout = UiLayout.modern, Size size = const Size(1366, 768)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await DatabaseHelper().switchToFile('pro_offer_${dbCounter++}.db');
      await BackendServices.settings.setSetting(SettingKey.uiLayout, layout.name);
      final customer = Customer(
          id: 'c1', name: 'Kannan', phone: '1', email: '', address: '', gstin: '');
      if (bills > 0) await CustomerService.insertCustomer(customer);
      for (var i = 0; i < bills; i++) {
        await InvoiceService.insertInvoice(Invoice(
            id: await InvoiceService.generateNextId(),
            invoiceNumber: await InvoiceService.generateNextInvoiceNumber('Invoice'),
            customer: customer, type: 'Invoice', items: [], date: DateTime.now(),
            currencyCode: 'INR', currencySymbol: 'Rs.'));
      }
    });
    await show(tester, role: role, locale: locale, config: config);
  }

  /// Scrolls to it first: the test font makes these pages longer.
  Future<void> tapOn(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump();
    await tester.tap(finder);
  }

  final window = find.byType(ProOfferDialog);
  final tags = find.byType(ProTag);

  /// As if the window was last open a day earlier.
  Future<void> yesterday() async {
    final prefs = await SharedPreferences.getInstance();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    expect(prefs.getString('pro_offer_shown'), today);
    final day = DateTime.now().subtract(const Duration(days: 1));
    await prefs.setString('pro_offer_shown', day.toIso8601String().substring(0, 10));
  }

  group('the window', () {
    testWidgets('opens once a day, and says the price and the date', (tester) async {
      await openApp(tester);
      expect(window, findsOneWidget);
      final l10n = AppLocalizations.of(tester.element(window))!;
      expect(find.text('Invoiceo Pro is here'), findsOneWidget);
      expect(find.text(l10n.proBuy('₹149')), findsOneWidget);
      expect(find.textContaining('₹149 till ${later.day} '), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('proOfferNotNow')));
      await settle(tester);
      expect(window, findsNothing);
      expect(launcher.opened, isEmpty);
      await show(tester); // again on the same day
      expect(window, findsNothing);
      await yesterday();
      await show(tester); // the next day
      expect(window, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('proOfferClose')));
      await settle(tester);
      await show(tester);
      expect(window, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Don’t show again" stops it for good; unticked, it comes back', (tester) async {
      await openApp(tester);
      Checkbox box() => tester.widget(find.byType(Checkbox));
      expect(box().value, isFalse);
      await tapOn(tester, find.text('Don’t show again'));
      await settle(tester);
      expect(box().value, isTrue);
      await tester.tap(find.byKey(const ValueKey('proOfferNotNow')));
      await settle(tester);
      await yesterday();
      await show(tester);
      expect(window, findsNothing);
      expect(tags, findsNWidgets(3), reason: 'the menu stays');

      SharedPreferences.setMockInitialValues({});
      await show(tester);
      await tapOn(tester, find.byType(Checkbox));
      await settle(tester);
      expect(box().value, isTrue);
      await tapOn(tester, find.byType(Checkbox));
      await settle(tester);
      expect(box().value, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      await yesterday();
      await show(tester);
      expect(window, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('its buttons open the website; Esc and X close it', (tester) async {
      for (final (key, url) in [
        ('proOfferBuy', 'https://invoiceo.in/buy.html'),
        ('proOfferMore', 'https://invoiceo.in/pro.html'),
        ('proOfferClose', null),
        ('Esc', null),
      ]) {
        SharedPreferences.setMockInitialValues({});
        launcher.opened.clear();
        await openApp(tester);
        expect(window, findsOneWidget, reason: key);
        if (key == 'Esc') {
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        } else {
          await tester.tap(find.byKey(ValueKey(key)));
        }
        await settle(tester);
        expect(window, findsNothing, reason: key);
        expect(launcher.opened, [if (url != null) url], reason: key);
      }
    });

    testWidgets('not before the first bill, not for staff, not in a customer build, not after the offer',
        (tester) async {
      await openApp(tester, bills: 0);
      expect(window, findsNothing, reason: 'no bill yet');
      expect(tags, findsNWidgets(3), reason: 'the menu is there from the start');
      await show(tester, role: 'user');
      expect(window, findsNothing, reason: 'staff');
      expect(tags, findsNothing, reason: 'staff');
      await openApp(tester, config: _config(updates: false));
      expect(window, findsNothing, reason: 'customer build');
      expect(tags, findsNothing, reason: 'customer build');
      ProOfferService.platformOverride = false;
      await openApp(tester);
      expect(window, findsNothing, reason: 'Mac and Linux');
      expect(tags, findsNothing, reason: 'Mac and Linux');
      ProOfferService.platformOverride = true;
      ProOfferService.readOverride = () async => _file(DateTime(2026, 1, 1));
      await openApp(tester);
      expect(window, findsNothing, reason: 'the offer is over');
      expect(tags, findsNWidgets(3), reason: 'the pages stay, without the price');
    });
  });

  group('the menu and its pages', () {
    Future<void> openQuiet(WidgetTester tester,
        {UiLayout layout = UiLayout.modern, String? locale, Size size = const Size(1366, 768)}) async {
      SharedPreferences.setMockInitialValues({'pro_offer_stopped': true});
      await openApp(tester, layout: layout, locale: locale, size: size);
      expect(window, findsNothing);
    }

    for (final layout in UiLayout.values) {
      testWidgets('${layout.name}: each item opens its page', (tester) async {
        await openQuiet(tester, layout: layout);
        for (final (item, title) in [
          ('Suppliers', 'Know what you owe every supplier'),
          ('Purchases', 'Enter a purchase, and your stock goes up'),
          ('Expenses', 'Note rent, salary and daily expenses'),
        ]) {
          await tapOn(tester, find.text(item).last);
          await settle(tester, 8);
          expect(find.text(title), findsOneWidget);
          expect(tags, findsNWidgets(4), reason: 'three in the menu, one in the title');
          expect(find.text('Get Pro for ₹149'), findsOneWidget);
        }
        await tapOn(tester, find.byKey(const ValueKey('proPageBuy')));
        await tapOn(tester, find.byKey(const ValueKey('proPageMore')));
        expect(launcher.opened,
            ['https://invoiceo.in/buy.html', 'https://invoiceo.in/pro.html']);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the cards on the Suppliers page open the other two', (tester) async {
      await openQuiet(tester);
      for (final (card, title) in [
        ('purchases', 'Enter a purchase, and your stock goes up'),
        ('expenses', 'Note rent, salary and daily expenses'),
      ]) {
        await tester.tap(find.byKey(const ValueKey('modernNav_Suppliers')));
        await settle(tester, 8);
        // Its own card is only a sign of where you are.
        expect(tester.widget<InkWell>(find.byKey(const ValueKey('proCard_suppliers'))).onTap,
            isNull);
        await tapOn(tester, find.byKey(ValueKey('proCard_$card')));
        await settle(tester, 8);
        expect(find.byKey(const ValueKey('proCard_suppliers')), findsNothing);
        expect(find.text(title), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the bill on the Expenses page adds up', (tester) async {
      await openQuiet(tester);
      await tester.tap(find.byKey(const ValueKey('modernNav_Expenses')));
      await settle(tester, 8);
      expect(find.text('₹2,999'), findsOneWidget);
      expect(find.text('− ₹2,850'), findsOneWidget);
      expect(find.text('₹149'), findsOneWidget);
      final next = DateTime(later.year, later.month, later.day + 1);
      expect(find.textContaining('Price from ${next.day} '), findsOneWidget);
      expect(find.textContaining('till ${later.day} '), findsOneWidget);
      // The sample month: the rows and their sum.
      expect(15000 + 23000 + 2840 + 2830, 43670);
      for (final sum in ['15,000', '23,000', '2,840', '2,830', '43,670']) {
        expect(find.text('Rs. $sum'), findsOneWidget);
      }
    });

    testWidgets('a price that is not lower: the bill has no "Launch offer" line',
        (tester) async {
      ProOfferService.readOverride = () async => _file(later, price: '₹2,999');
      await openQuiet(tester);
      await tester.tap(find.byKey(const ValueKey('modernNav_Expenses')));
      await settle(tester, 8);
      expect(find.text('Launch offer'), findsNothing);
      expect(find.text('Get Pro for ₹2,999'), findsOneWidget);
    });

    testWidgets('after the offer: no price, and the button opens the website', (tester) async {
      ProOfferService.readOverride = () async => _file(DateTime(2026, 1, 1));
      await openQuiet(tester);
      for (final page in ['Suppliers', 'Purchases', 'Expenses']) {
        launcher.opened.clear();
        await tester.tap(find.byKey(ValueKey('modernNav_$page')));
        await settle(tester, 8);
        expect(find.textContaining('₹'), findsNothing, reason: page);
        expect(find.textContaining('Launch'), findsNothing, reason: page);
        expect(find.byKey(const ValueKey('proPageMore')), findsNothing, reason: page);
        await tapOn(tester, find.text('See the price'));
        expect(launcher.opened, ['https://invoiceo.in/pro.html'], reason: page);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('hidden, brought back with Undo, hidden again, and back in Software Info',
        (tester) async {
      await openQuiet(tester, size: const Size(1366, 900));
      Future<void> hide() async {
        await tester.tap(find.text('Suppliers'));
        await settle(tester, 8);
        await tapOn(tester, find.byKey(const ValueKey('proPageHide')));
        await settle(tester, 8);
        expect(tags, findsNothing);
        expect(await ProOfferService.isMenuHidden(), isTrue);
      }
      await hide();
      expect(find.textContaining('Settings > Software Info'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await settle(tester, 8);
      expect(tags, findsNWidgets(3));
      expect(await ProOfferService.isMenuHidden(), isFalse);

      await hide();
      await show(tester); // the next start
      expect(tags, findsNothing);
      await tester.tap(find.byKey(const ValueKey('modernNav_Settings')));
      await settle(tester, 8);
      await tester.tap(find.text('Software Info').first);
      await settle(tester, 8);
      final toggle = find.byKey(const ValueKey('proMenuSwitch'));
      await tester.ensureVisible(toggle);
      await tester.pump();
      expect(tester.widget<Switch>(toggle).value, isFalse);
      await tester.tap(toggle);
      await settle(tester, 8);
      expect(tags, findsNWidgets(3));
      expect(await ProOfferService.isMenuHidden(), isFalse);
      expect(tester.takeException(), isNull);
    });

    Future<void> softwareInfo(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('modernNav_Settings')));
      await settle(tester, 8);
      await tapOn(tester, find.text('Software Info').first);
      await settle(tester, 8);
    }

    testWidgets('Software Info: the Pro card, its price and its two buttons', (tester) async {
      await openQuiet(tester);
      await softwareInfo(tester);
      expect(find.byType(ProHighlightsCard), findsOneWidget);
      expect(find.text('₹149'), findsOneWidget);
      expect(find.text('₹2,999'), findsOneWidget);
      for (final text in [
        'Know what you owe every supplier',
        'Enter a purchase, and your stock goes up',
        'Note rent, salary and daily expenses',
        'GST worked out: CGST + SGST, or IGST',
        'Keep the supplier’s bill: PDF, Excel or photo',
        'Send goods back with a debit note',
      ]) {
        expect(find.text(text), findsOneWidget);
      }
      launcher.opened.clear();
      await tapOn(tester, find.byKey(const ValueKey('proInfoBuy')));
      await tapOn(tester, find.byKey(const ValueKey('proInfoMore')));
      expect(launcher.opened,
          ['https://invoiceo.in/buy.html', 'https://invoiceo.in/pro.html']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Software Info after the offer: no price', (tester) async {
      ProOfferService.readOverride = () async => _file(DateTime(2026, 1, 1));
      await openQuiet(tester);
      await softwareInfo(tester);
      expect(find.byType(ProHighlightsCard), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);
      expect(find.byKey(const ValueKey('proInfoMore')), findsNothing);
      launcher.opened.clear();
      await tapOn(tester, find.text('See the price'));
      expect(launcher.opened, ['https://invoiceo.in/pro.html']);
    });

    testWidgets('Software Info: no Pro card in a customer build or on another system',
        (tester) async {
      SharedPreferences.setMockInitialValues({'pro_offer_stopped': true});
      await openApp(tester, config: _config(updates: false));
      await softwareInfo(tester);
      expect(find.byType(AppInfoScreen), findsOneWidget);
      expect(find.byType(ProHighlightsCard), findsNothing);
      expect(find.byKey(const ValueKey('proMenuSwitch')), findsNothing);
      ProOfferService.platformOverride = false; // as on a Mac
      await openApp(tester);
      await softwareInfo(tester);
      expect(find.byType(ProHighlightsCard), findsNothing);
    });

    testWidgets('the Pro card fits in every language and width, with and without an offer',
        (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final until in [later, DateTime(2026, 1, 1)]) {
        for (final locale in ['en', 'ta', 'hi', 'fr', 'es', 'ne', 'zh', 'bo']) {
          for (final width in const [820.0, 690.0, 640.0, 500.0, 420.0, 340.0]) {
            SharedPreferences.setMockInitialValues({});
            ProOfferService.readOverride = () async => _file(until);
            tester.view.physicalSize = Size(width, 900);
            await tester.pumpWidget(MaterialApp(
              key: UniqueKey(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale(locale),
              home: const Scaffold(body: SingleChildScrollView(child: ProHighlightsCard())),
            ));
            await settle(tester, 3);
            final buy = tester.widget<ProBuyButton>(find.byKey(const ValueKey('proInfoBuy')));
            expect(buy.ready, isTrue);
            expect(buy.offer == null, until != later);
            expect(tester.takeException(), isNull, reason: '$locale $width $until');
          }
        }
      }
    });

    testWidgets('hidden before the window ever opened: it stays away', (tester) async {
      SharedPreferences.setMockInitialValues({'pro_menu_hidden': true});
      await openApp(tester);
      expect(window, findsNothing);
      expect(tags, findsNothing);
    });

    testWidgets('Settings and Help stay in view in a short window', (tester) async {
      for (final size in const [Size(1366, 697), Size(1280, 660), Size(1280, 600)]) {
        await openQuiet(tester, size: size);
        for (final key in ['modernNav_Expenses', 'modernNav_Settings', 'modernNav_Help & Support']) {
          expect(tester.getRect(find.byKey(ValueKey(key))).bottom,
              lessThanOrEqualTo(size.height), reason: '$key at $size');
        }
        final settings = tester.getRect(find.byKey(const ValueKey('modernNav_Settings')));
        final help = tester.getRect(find.byKey(const ValueKey('modernNav_Help & Support')));
        expect(settings.bottom, lessThanOrEqualTo(help.top), reason: '$size');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('every language: the window and the pages fit', (tester) async {
      for (final locale in ['en', 'ta', 'hi', 'fr', 'es', 'ne', 'zh', 'bo']) {
        for (final size in const [Size(1366, 697), Size(900, 640)]) {
          SharedPreferences.setMockInitialValues({});
          await openApp(tester, locale: locale, size: size);
          expect(window, findsOneWidget, reason: '$locale $size');
          await tester.tap(find.byKey(const ValueKey('proOfferClose')));
          await settle(tester, 8);
          final l10n = lookupAppLocalizations(Locale(locale));
          for (final page in [l10n.navSuppliers, l10n.navPurchases, l10n.navExpenses]) {
            await tester.tap(find.byKey(ValueKey('modernNav_$page')));
            await settle(tester, 4);
            for (final button in ['proPageBuy', 'proPageMore', 'proPageHide']) {
              expect(find.byKey(ValueKey(button)), findsOneWidget, reason: '$page $locale');
            }
          }
          expect(tester.takeException(), isNull, reason: '$locale $size');
        }
      }
    });
  });
}
