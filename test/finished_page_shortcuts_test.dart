// The "Invoice Created" page takes the keyboard shortcuts at once. Up to
// 1.0.20 they did nothing until a click when the bill was made while the
// product search box had the focus: the box went away and took the focus
// with it.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/invoice_service.dart';
import 'package:invoiceo/database/product_service.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/models/product.dart';
import 'package:invoiceo/providers/sqlite_repository_overrides.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_company_info_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_installation_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_invoice_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_payment_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_settings_repository.dart';
import 'package:invoiceo/screens/create_invoice_screen_modern.dart';
import 'package:invoiceo/screens/create_invoice_screen_v2.dart';
import 'package:invoiceo/services/backend_services.dart';
import 'package:invoiceo/services/invoice_pdf_services.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  var dbCounter = 0;
  final printed = <String>[]; // ids of invoices the app tried to print
  final previewed = <String>[]; // and to preview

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
    tmp = Directory.systemTemp.createTempSync('invoiceo_finished_keys');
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
    printed.clear();
    previewed.clear();
    InvoicePdfServices.printHook = (context, invoice) async {
      printed.add(invoice.id);
    };
    InvoicePdfServices.previewHook = (context, invoice) async {
      previewed.add(invoice.id);
    };
  });
  tearDown(() {
    InvoicePdfServices.printHook = null;
    InvoicePdfServices.previewHook = null;
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
          () => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<int> invoiceCount(WidgetTester tester) async =>
      (await tester.runAsync(() async => (await InvoiceService.getAllInvoices()).length))!;

  Future<void> open(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(ProviderScope(
      overrides: sqliteRepositoryOverrides,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: screen),
      ),
    ));
    await settle(tester);
    await settle(tester);
  }

  Future<void> openNew(WidgetTester tester, bool modern) async {
    await tester.runAsync(() async {
      await DatabaseHelper().switchToFile('finished_keys_${dbCounter++}.db');
      await ProductService.insertProduct(Product(
          id: 'a', name: 'Alpha Soap', description: '', price: 11,
          stock: 0, hsncode: '1001', tax_rate: 0, unlimitedStock: true));
      await BackendServices.settings
          .setSetting(SettingKey.autoPrintAfterCreate, 'false');
    });
    await open(
        tester,
        modern
            ? const CreateInvoiceScreenModern()
            : const CreateInvoiceScreenV2());
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key,
      {bool ctrl = true}) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(key);
    await tester.sendKeyUpEvent(key);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    await settle(tester);
    await settle(tester);
  }

  // Fills a bill as most people do: the name, then an item from the search
  // box. The search box keeps the focus after Add.
  Future<void> fill(WidgetTester tester, bool modern) async {
    await tester.enterText(
        modern
            ? find.byKey(const ValueKey('modernCustomerName'))
            : find.widgetWithText(TextField, 'Customer Name *').first,
        'mad');
    await tester.pump();
    final search = find.widgetWithText(
        TextField, 'Search & add a product or service (Ctrl+F)');
    await tester.tap(search);
    await tester.enterText(search, 'Alpha');
    await settle(tester);
    await tester.tap(find.textContaining('Alpha Soap').last);
    await settle(tester);
    final add = find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Add'));
    if (add.evaluate().isNotEmpty) await tester.tap(add);
    await settle(tester);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
        .clearSnackBars();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(search);
    await settle(tester);
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
  }

  final finished = find.text('Invoice Created Successfully!');

  Future<void> tapCreate(WidgetTester tester, bool modern) async {
    final create = modern
        ? find.byKey(const ValueKey('modernCreate'))
        : find.byIcon(Icons.save_outlined).last;
    await tester.ensureVisible(create);
    await tester.pump();
    await tester.tap(create);
    await settle(tester);
    await settle(tester);
  }

  group('the keys work on the finished page at once, without a click:', () {
    for (final modern in [true, false]) {
      final layout = modern ? 'Modern' : 'Standard';
      final ways = <String, Future<void> Function(WidgetTester)>{
        'the Create button': (t) => tapCreate(t, modern),
        'Ctrl+S': (t) => press(t, LogicalKeyboardKey.keyS),
        if (modern) 'Ctrl+P': (t) => press(t, LogicalKeyboardKey.keyP),
        if (modern) 'F11': (t) => press(t, LogicalKeyboardKey.f11, ctrl: false),
      };
      for (final way in ways.entries) {
        testWidgets('$layout, made with ${way.key}: print, preview, new',
            (tester) async {
          await openNew(tester, modern);
          await fill(tester, modern);
          await way.value(tester);
          expect(finished, findsOneWidget);
          printed.clear();

          await press(tester, LogicalKeyboardKey.keyP);
          expect(printed, hasLength(1), reason: 'Ctrl+P prints it again');
          if (modern) {
            await press(tester, LogicalKeyboardKey.f11, ctrl: false);
            expect(printed, hasLength(2), reason: 'F11 too');
          }

          await press(tester, LogicalKeyboardKey.keyO);
          expect(previewed, hasLength(1), reason: 'Ctrl+O');

          await press(tester,
              modern ? LogicalKeyboardKey.keyN : LogicalKeyboardKey.keyQ);
          expect(finished, findsNothing, reason: 'a new invoice');
          expect(await invoiceCount(tester), 1);

          // The new form takes keys as well.
          await press(tester, LogicalKeyboardKey.keyM);
          expect(find.byType(AlertDialog), findsOneWidget, reason: 'Ctrl+M');
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('Modern: Ctrl+R a new receipt, Ctrl+Q a new invoice',
        (tester) async {
      await openNew(tester, true);
      await fill(tester, true);
      await press(tester, LogicalKeyboardKey.keyS);
      expect(finished, findsOneWidget);
      await press(tester, LogicalKeyboardKey.keyR);
      expect(finished, findsNothing);
      expect(find.text('Receipt'), findsWidgets);

      await openNew(tester, true);
      await fill(tester, true);
      await press(tester, LogicalKeyboardKey.keyS);
      expect(finished, findsOneWidget);
      await press(tester, LogicalKeyboardKey.keyQ);
      expect(finished, findsNothing);
    });
  });

  for (final modern in [true, false]) {
    final layout = modern ? 'Modern' : 'Standard';
    testWidgets('$layout, an edited invoice: Ctrl+S, then Ctrl+P prints it',
        (tester) async {
      await openNew(tester, modern);
      await fill(tester, modern);
      await tapCreate(tester, modern);
      expect(finished, findsOneWidget);
      final saved = (await tester.runAsync(() async => InvoiceService
          .getInvoiceById((await InvoiceService.getAllInvoices()).single.id)))!;
      await open(
          tester,
          modern
              ? CreateInvoiceScreenModern(invoiceToEdit: saved)
              : CreateInvoiceScreenV2(invoiceToEdit: saved));
      final search = find.widgetWithText(
          TextField, 'Search & add a product or service (Ctrl+F)');
      await tester.tap(search);
      await settle(tester);
      printed.clear();
      await press(tester, LogicalKeyboardKey.keyS);
      expect(search, findsNothing, reason: 'the finished page');
      await press(tester, LogicalKeyboardKey.keyP);
      expect(printed, [saved.id]);
    });
  }

  testWidgets('Modern: Ctrl+P while editing keeps the text box you are in',
      (tester) async {
    await openNew(tester, true);
    await fill(tester, true);
    await tapCreate(tester, true);
    final saved = (await tester.runAsync(() async => InvoiceService
        .getInvoiceById((await InvoiceService.getAllInvoices()).single.id)))!;
    await open(tester, CreateInvoiceScreenModern(invoiceToEdit: saved));
    final search = find.widgetWithText(
        TextField, 'Search & add a product or service (Ctrl+F)');
    await tester.tap(search);
    await settle(tester);
    await press(tester, LogicalKeyboardKey.keyP);
    expect(search, findsOneWidget, reason: 'the form stays open');
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
  });
}
