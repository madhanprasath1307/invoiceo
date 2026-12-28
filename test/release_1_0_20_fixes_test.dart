// The bugs fixed in Invoiceo 1.0.20 and Invoiceo Pro 2.0.4:
//  1. Scanning the same item again counts up when its barcode is saved as the
//     SKU code (it only did so for a code in the HSN box).
//  2. Delete on the Standard dashboard moves the bill to Trash, like the
//     Invoices page. It used to delete it for ever.
//  3. The words at the top of the payment windows can be read in the light
//     theme (they were white on white).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoiceo/common/app_config.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/customer_service.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/invoice_service.dart';
import 'package:invoiceo/database/product_service.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/models/customer.dart';
import 'package:invoiceo/models/invoice.dart';
import 'package:invoiceo/models/invoice_item.dart';
import 'package:invoiceo/models/product.dart';
import 'package:invoiceo/models/user.dart';
import 'package:invoiceo/providers/sqlite_repository_overrides.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_company_info_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_installation_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_invoice_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_payment_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_settings_repository.dart';
import 'package:invoiceo/screens/create_invoice_screen_modern.dart';
import 'package:invoiceo/screens/create_invoice_screen_v2.dart';
import 'package:invoiceo/screens/dashboard_screen.dart';
import 'package:invoiceo/services/backend_services.dart';
import 'package:invoiceo/theme/app_theme.dart';
import 'package:invoiceo/widgets/apply_customer_payment_dialog.dart';
import 'package:invoiceo/widgets/apply_payment_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _digitKeys = [
  LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6, LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8, LogicalKeyboardKey.digit9,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  var dbCounter = 0;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    BackendServices.configure(
      settings: SqliteSettingsRepository(),
      companyInfo: SqliteCompanyInfoRepository(),
      invoices: SqliteInvoiceRepository(),
      payments: SqlitePaymentRepository(),
      installation: SqliteInstallationRepository(),
    );
    tmp = Directory.systemTemp.createTempSync('invoiceo_1_0_20');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tmp.path);
  });
  tearDownAll(() async {
    await DatabaseHelper().close();
    tmp.deleteSync(recursive: true);
  });
  setUp(() => SharedPreferences.setMockInitialValues(
      {'pro_welcome_shown': true, 'pro_offer_stopped': true}));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester
          .runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show(WidgetTester tester, Widget home,
      {ThemeMode mode = ThemeMode.light}) async {
    tester.view.physicalSize = const Size(1800, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: sqliteRepositoryOverrides,
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: mode,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ));
    await settle(tester);
  }

  final customer = Customer(
      id: 'c1', name: 'Asha', email: '', phone: '9000000001', address: '',
      gstin: '');
  Product product(String id, String name, double price, {String hsn = ''}) =>
      Product(
          id: id, name: name, description: '', price: price, stock: 10,
          hsncode: hsn, tax_rate: 0);

  group('a second scan of the same item (barcode saved as SKU)', () {
    Future<void> scan(WidgetTester tester, String code) async {
      for (final ch in code.split('')) {
        final key = _digitKeys[int.parse(ch)];
        await tester.sendKeyDownEvent(key, character: ch);
        await tester.sendKeyUpEvent(key);
        await tester.pump(const Duration(milliseconds: 5));
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 700));
      await settle(tester);
    }

    String qty(WidgetTester tester) => tester
        .widget<TextField>(find
            .descendant(
                of: find.byType(AlertDialog), matching: find.byType(TextField))
            .first)
        .controller!
        .text;
    Finder prompt(String name) => find.descendant(
        of: find.byType(AlertDialog), matching: find.textContaining('$name ('));

    for (final (label, screen) in [
      ('Standard', const Scaffold(body: CreateInvoiceScreenV2())),
      ('Modern', const Scaffold(body: CreateInvoiceScreenModern())),
    ]) {
      testWidgets('$label: quantity 2, then 3; another item still waits its turn',
          (tester) async {
        await tester.runAsync(() async {
          await DatabaseHelper().switchToFile('fix20_${dbCounter++}.db');
          // The same HSN on both: only the SKU tells them apart.
          for (final (id, name, sku) in [
            ('a', 'Alpha Soap', '8901234567890'),
            ('b', 'Beta Oil', '8909876543210'),
          ]) {
            await ProductService.insertProduct(
                product(id, name, 11, hsn: '3401'));
            await ProductService.upsertProductMetadata(
                ProductMetadata(productId: id, skuCode: sku));
          }
        });
        await show(tester, screen);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pump();

        await scan(tester, '8901234567890');
        expect(prompt('Alpha Soap'), findsOneWidget);
        await scan(tester, '8901234567890');
        expect(prompt('Alpha Soap'), findsOneWidget);
        expect(qty(tester), '2');
        await scan(tester, '8901234567890');
        expect(qty(tester), '3');

        await scan(tester, '8909876543210');
        expect(prompt('Alpha Soap'), findsOneWidget);
        expect(qty(tester), '3', reason: 'another item is not one more of this');
        await tester.tap(find.descendant(
            of: find.byType(AlertDialog), matching: find.text('Add')));
        await tester.pump();
        await settle(tester);
        expect(prompt('Beta Oil'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('Delete on the Standard dashboard moves the bill to Trash',
      (tester) async {
    late String id;
    await tester.runAsync(() async {
      await DatabaseHelper().switchToFile('fix20_${dbCounter++}.db');
      await BackendServices.settings
          .setSetting(SettingKey.uiLayout, 'standard');
      await CustomerService.insertCustomer(customer);
      final p = product('p1', 'Rice', 50);
      await ProductService.insertProduct(p);
      await InvoiceService.insertInvoice(Invoice(
          id: 'inv1', type: 'Invoice', customer: customer,
          items: [InvoiceItem(product: p, quantity: 2)],
          date: DateTime.now()));
      id = (await InvoiceService.getAllInvoices()).single.id;
    });
    await show(
        tester,
        DashboardScreen(User(
            id: 'u1', username: 'admin', password: 'x', userType: 'admin')));

    final delete = find.byIcon(Icons.delete_outline).first;
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await settle(tester);
    // Says where it goes, and nothing about "cannot be undone".
    expect(find.text('Move to Trash'), findsNWidgets(2));
    expect(find.textContaining('undone'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await settle(tester);
    await tester.runAsync(() async =>
        expect((await InvoiceService.getAllInvoices()).length, 1));

    await tester.tap(delete);
    await settle(tester);
    await tester.tap(find.text('Move to Trash').last);
    await settle(tester);
    expect(find.text('Invoice moved to trash.'), findsOneWidget);
    expect(find.byIcon(Icons.delete_outline), findsNothing,
        reason: 'gone from the recent list');
    await tester.runAsync(() async {
      expect(await InvoiceService.getAllInvoices(), isEmpty);
      expect(await InvoiceService.getTotalInvoiceCountIncludingTrashed(), 1);
      await InvoiceService.restoreInvoice(id);
      final back = (await InvoiceService.getAllInvoices()).single;
      expect(back.items.single.quantity, 2);
    });
    expect(tester.takeException(), isNull);
  });

  group('the payment windows can be read', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
    }

    void checkHeader(WidgetTester tester, Type dialog, String title) {
      final text = find.descendant(
          of: find.byType(dialog), matching: find.text(title));
      final bar = tester
          .widgetList<Container>(
              find.ancestor(of: text.first, matching: find.byType(Container)))
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .first
          .color!;
      final close = tester.widget<Icon>(find.descendant(
          of: find.byType(dialog), matching: find.byIcon(Icons.close)).first);
      expect(contrast(tester.widget<Text>(text.first).style!.color!, bar),
          greaterThan(4.5));
      expect(contrast(close.color!, bar), greaterThan(4.5));
    }

    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('${mode.name} theme', (tester) async {
        late Invoice invoice;
        await tester.runAsync(() async {
          await DatabaseHelper().switchToFile('fix20_${dbCounter++}.db');
          await CustomerService.insertCustomer(customer);
          final p = product('p1', 'Rice', 50);
          await ProductService.insertProduct(p);
          await InvoiceService.insertInvoice(Invoice(
              id: 'inv1', type: 'Invoice', customer: customer,
              items: [InvoiceItem(product: p, quantity: 2)],
              date: DateTime.now()));
          invoice = (await InvoiceService.getAllInvoices()).single;
        });
        await show(
            tester,
            Scaffold(
                body: ApplyPaymentDialog(
                    invoice: invoice, onPaymentRecorded: () {})),
            mode: mode);
        final l10n = AppLocalizations.of(
            tester.element(find.byType(ApplyPaymentDialog)))!;
        checkHeader(tester, ApplyPaymentDialog, l10n.actionRecordPayment);

        await show(
            tester,
            Scaffold(
                body: ApplyCustomerPaymentDialog(
                    customer: customer, onPaymentApplied: () {})),
            mode: mode);
        final title = tester
            .widgetList<Text>(find.descendant(
                of: find.byType(ApplyCustomerPaymentDialog),
                matching: find.byType(Text)))
            .firstWhere((t) => t.style?.fontSize == 18)
            .data!;
        checkHeader(tester, ApplyCustomerPaymentDialog, title);
        expect(tester.takeException(), isNull);
      });
    }
  });

  test('the support address', () {
    expect(AppConfig.supportEmail, 'support@invoiceo.in');
  });
}
