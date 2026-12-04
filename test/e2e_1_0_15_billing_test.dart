// Release QA for the 1.0.15 billing fixes, end to end on the REAL New Invoice
// screen (DashboardScreen on a fresh database), Modern layout and, where the
// fix touches it, the Standard layout:
//
//  1. Tax-inclusive line discount shown and printed before tax
//     (Subtotal - Discount + Tax = Total).
//  2. 10-digit cap on amount, price, quantity and discount inputs.
//  3. 1000-character cap on the line Description.
//  4. Barcode / SKU search: an exact SKU wins, even past the 30-row page.
//  5. Standard layout product dropdown: a slow mouse click on a row adds it.
//  6. Extra charge Amount field: digits, '.' and '-' only.
//
// A test that shows a real app bug is kept with `skip: 'BUG: ...'`.
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/invoice_service.dart';
import 'package:invoiceo/database/product_service.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/layouts/ui_layout.dart';
import 'package:invoiceo/models/invoice.dart';
import 'package:invoiceo/models/product.dart';
import 'package:invoiceo/models/user.dart';
import 'package:invoiceo/providers/sqlite_repository_overrides.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_company_info_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_installation_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_invoice_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_payment_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_settings_repository.dart';
import 'package:invoiceo/screens/dashboard_screen.dart';
import 'package:invoiceo/services/backend_services.dart';
import 'package:invoiceo/services/invoice_pdf_services.dart';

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
    tmp = Directory.systemTemp.createTempSync('invoiceo_e2e_1015');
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
    // Nothing is ever sent to a printer or a preview window.
    InvoicePdfServices.printHook = (c, i) async {};
    InvoicePdfServices.previewHook = (c, i) async {};
  });
  tearDown(() {
    InvoicePdfServices.printHook = null;
    InvoicePdfServices.previewHook = null;
  });

  Future<void> settle(WidgetTester tester, [int n = 12]) async {
    for (var i = 0; i < n; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<T> db<T>(WidgetTester tester, Future<T> Function() fn) async =>
      (await tester.runAsync(fn)) as T;

  final admin = User(id: 'u1', username: 'admin', password: 'x', userType: 'admin');

  /// A fresh, empty database, then the whole app (DashboardScreen) on top.
  Future<void> openApp(WidgetTester tester,
      {UiLayout layout = UiLayout.modern,
      Size size = const Size(1700, 1050),
      Future<void> Function()? seed}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await DatabaseHelper().switchToFile('e2e_1015_${dbCounter++}.db');
      await BackendServices.settings.setSetting(SettingKey.uiLayout, layout.name);
      if (seed != null) await seed();
    });
    final container = ProviderContainer(overrides: sqliteRepositoryOverrides);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: DashboardScreen(admin),
      ),
    ));
    await settle(tester);
  }

  Future<void> nav(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(ValueKey('modernNav_$label')));
    await settle(tester);
  }

  /// The New Invoice page in either layout, with a walk-in customer.
  Future<void> openNewInvoice(WidgetTester tester, UiLayout layout,
      {String customer = 'Walk In'}) async {
    if (layout == UiLayout.modern) {
      await nav(tester, 'New Invoice');
      final name = find.byKey(const ValueKey('modernCustomerName'));
      await tester.tap(name);
      await tester.enterText(name, customer);
    } else {
      await tester.tap(find.byIcon(Icons.receipt_outlined));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Customer Name *'), customer);
    }
    await tester.pump();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
  }

  Future<void> clearSnacks(WidgetTester tester) async {
    for (final e in find.byType(Scaffold).evaluate()) {
      ScaffoldMessenger.maybeOf(e)?.clearSnackBars();
    }
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Product prod(String id, String name, double price,
          {double stock = 100, int tax = 0, String hsn = '', bool incl = false}) =>
      Product(
          id: id,
          name: name,
          description: '',
          price: price,
          stock: stock,
          hsncode: hsn,
          tax_rate: tax,
          priceIncludesTax: incl);

  // ── New Invoice page helpers ───────────────────────────────────────────────
  // Same label in both layouts.
  final searchBox =
      find.widgetWithText(TextField, 'Search & add a product or service (Ctrl+F)');

  /// Types [query] in the product search, presses Enter (what a barcode
  /// scanner does), fills the add prompt and presses Add.
  Future<void> addItem(WidgetTester tester, String query,
      {String? qty, String? disc}) async {
    await tester.tap(searchBox);
    await tester.pump();
    await tester.enterText(searchBox, query);
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    final dialog = find.byType(AlertDialog);
    expect(dialog, findsOneWidget, reason: 'the add prompt for "$query"');
    if (qty != null) {
      await tester.enterText(
          find.descendant(of: dialog, matching: find.byType(TextField)).first, qty);
      await tester.pump();
    }
    if (disc != null) {
      await tester.enterText(
          find.descendant(of: dialog, matching: find.widgetWithText(TextField, 'Discount')),
          disc);
      await tester.pump();
    }
    await tester.tap(find.descendant(of: dialog, matching: find.text('Add')).last);
    await tester.pump();
    await settle(tester);
    final anyway = find.text('Add Anyway');
    if (anyway.evaluate().isNotEmpty) {
      await tester.tap(anyway);
      await settle(tester);
    }
  }

  Future<void> cell(WidgetTester tester, String key, String value) async {
    await tester.enterText(find.byKey(ValueKey(key)), value);
    await tester.pump();
  }

  /// Types [text] one character at a time (after clearing the field), the
  /// way a person or a pasted-in-pieces scanner does: every step goes
  /// through the field's input formatters with the previous text as the
  /// old value.
  Future<void> typeChars(WidgetTester tester, Finder field, String text) async {
    await tester.enterText(field, '');
    for (var i = 1; i <= text.length; i++) {
      await tester.enterText(field, text.substring(0, i));
    }
    await tester.pump();
  }

  String textOf(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  Future<void> openCharges(WidgetTester tester) async {
    if (find.text('Add Row').evaluate().isEmpty) {
      await tester.ensureVisible(find.byKey(const ValueKey('modernCharges')));
      await tester.tap(find.byKey(const ValueKey('modernCharges')));
      await tester.pump();
    }
  }

  /// Adds a charge row and returns its Amount field.
  Future<Finder> addChargeRow(WidgetTester tester) async {
    await openCharges(tester);
    await tester.ensureVisible(find.text('Add Row'));
    await tester.tap(find.text('Add Row'));
    await tester.pump();
    return find.widgetWithText(TextField, 'Amount').last;
  }

  Future<void> create(WidgetTester tester, UiLayout layout) async {
    await clearSnacks(tester);
    final b = layout == UiLayout.modern
        ? find.byKey(const ValueKey('modernCreate'))
        : find.textContaining('Create Invoice (Ctrl+S)');
    await tester.ensureVisible(b);
    await tester.pump();
    await tester.tap(b);
    await settle(tester);
    await settle(tester);
  }

  Future<Invoice> onlyInvoice(WidgetTester tester) async {
    final all = (await db(tester, InvoiceService.getAllInvoices)).where((i) => i.type == 'Invoice');
    expect(all, hasLength(1));
    return (await db<dynamic>(tester, () => InvoiceService.getInvoiceById(all.single.id)))!;
  }

  /// The totals card: the Column that holds the "Discount:" row.
  Finder totalsFooter() =>
      find.ancestor(of: find.text('Discount:'), matching: find.byType(Column)).first;

  /// The amount printed on the totals row whose label matches [label]
  /// (Standard prints "Subtotal:", Modern "Subtotal": the colon is dropped).
  String totalsRow(WidgetTester tester, Finder footer, bool Function(String) label) {
    String bare(String s) => s.endsWith(':') ? s.substring(0, s.length - 1) : s;
    final l = find.descendant(
        of: footer,
        matching: find.byWidgetPredicate((w) => w is Text && label(bare(w.data ?? ''))));
    expect(l, findsOneWidget);
    final row = find.ancestor(of: l, matching: find.byType(Row)).first;
    final texts = tester.widgetList<Text>(find.descendant(of: row, matching: find.byType(Text)));
    return texts.last.data!;
  }

  int paise(double v) => (v * 100).round();

  // ════════════════════════════════════════════════════════════════════════
  group('1. Tax-inclusive line discount is shown before tax', () {
    for (final layout in UiLayout.values) {
      testWidgets('${layout.name}: 100 incl. 18%, discount 10 -> '
          'Subtotal 84.75, Discount -8.48, Tax 13.73, Total 90.00; saved the same',
          (tester) async {
        await openApp(tester, layout: layout, seed: () async {
          await ProductService.insertProduct(
              prod('tea', 'Masala Tea', 100, tax: 18, hsn: '0902', incl: true));
        });
        await openNewInvoice(tester, layout);
        if (layout == UiLayout.modern) {
          await addItem(tester, 'Masala');
          await cell(tester, 'qty_0', '1');
          await cell(tester, 'disc_0', '10');
        } else {
          await addItem(tester, 'Masala', qty: '1', disc: '10');
        }
        await settle(tester);
        expect(tester.takeException(), isNull);

        final footer = totalsFooter();
        if (layout == UiLayout.modern) {
          expect(find.descendant(of: find.byKey(const ValueKey('modernTotals')), matching: footer),
              findsOneWidget, reason: 'the Modern totals card');
        }
        expect(totalsRow(tester, footer, (s) => s == 'Subtotal'), contains('84.75'));
        final disc = totalsRow(tester, footer, (s) => s == 'Discount');
        expect(disc, startsWith('-'));
        expect(disc, contains('8.48'));
        expect(disc, isNot(contains('10.00')), reason: 'the discount before tax, not as typed');
        expect(totalsRow(tester, footer, (s) => s.startsWith('Tax')), contains('13.73'));
        expect(totalsRow(tester, footer, (s) => s == 'Total'), contains('90.00'));

        await create(tester, layout);
        expect(tester.takeException(), isNull);
        final inv = await onlyInvoice(tester);
        expect(inv.items.single.discount, 10, reason: 'the discount as typed is kept');
        expect(inv.items.single.product.priceIncludesTax, isTrue);
        expect(inv.taxableDiscount.toStringAsFixed(2), '8.48');
        expect(inv.grossSubtotal.toStringAsFixed(2), '84.75');
        expect(inv.tax.toStringAsFixed(2), '13.73');
        expect(inv.total.toStringAsFixed(2), '90.00');
        // The printed rows add up to the paisa.
        expect(paise(inv.grossSubtotal) - paise(inv.taxableDiscount) + paise(inv.tax),
            paise(inv.total));
      }, timeout: const Timeout(Duration(minutes: 2)));
    }
  });

  // ════════════════════════════════════════════════════════════════════════
  group('2. 10-digit cap on amount inputs (Modern)', () {
    testWidgets('qty, price, discount cells and a charge Amount keep 10 digits; '
        'decimals and a negative charge still go in; saved as typed', (tester) async {
      await openApp(tester, seed: () async {
        await ProductService.insertProduct(prod('box', 'Gift Box', 100, stock: 1000));
      });
      await openNewInvoice(tester, UiLayout.modern);
      await addItem(tester, 'Gift Box');

      for (final (key, reset) in [('qty_0', '1'), ('price_0', '100.00'), ('disc_0', '0')]) {
        final f = find.byKey(ValueKey(key));
        // Typed one key at a time: the 11th digit is refused.
        await typeChars(tester, f, '12345678901');
        expect(textOf(tester, f), '1234567890', reason: '$key typed');
        // Pasted in one go: the over-long value is refused, the old text stays.
        await cell(tester, key, reset);
        await cell(tester, key, '12345678901');
        expect(textOf(tester, f), reset, reason: '$key pasted');
        // 10 digits and decimals are fine; commas group thousands.
        await cell(tester, key, '1234567890.5');
        expect(textOf(tester, f), '1234567890.5', reason: '$key with decimals');
        await cell(tester, key, '1,234,567,890');
        expect(textOf(tester, f), '1,234,567,890', reason: '$key with commas');
        await cell(tester, key, reset);
        expect(tester.takeException(), isNull);
      }

      // The extra-charge Amount field.
      final amount = await addChargeRow(tester);
      await typeChars(tester, amount, '12345678901');
      expect(textOf(tester, amount), '1234567890');
      await tester.enterText(amount, '');
      await tester.enterText(amount, '12345678901');
      expect(textOf(tester, amount), '', reason: 'a pasted 11-digit value is refused');
      await tester.enterText(amount, '1234567890.5');
      expect(textOf(tester, amount), '1234567890.5');
      await typeChars(tester, amount, '-12345678901');
      expect(textOf(tester, amount), '-1234567890', reason: 'the minus does not count');
      await tester.enterText(amount, '-50');
      await tester.pump();
      expect(textOf(tester, amount), '-50', reason: 'a deduction is still accepted');

      // Save: price 1234567890.5, a -50 charge.
      await cell(tester, 'price_0', '1234567890.5');
      expect(textOf(tester, find.byKey(const ValueKey('price_0'))), '1234567890.5');
      await create(tester, UiLayout.modern);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('modernSuccess')), findsOneWidget);
      final inv = await onlyInvoice(tester);
      expect(inv.items.single.effectivePrice, 1234567890.5);
      expect(inv.items.single.quantity, 1);
      expect(inv.items.single.discount, 0);
      expect(inv.additionalCosts.map((c) => c.amount).toList(), [-50.0]);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  // ════════════════════════════════════════════════════════════════════════
  group('3. Line description is capped at 1000 characters', () {
    for (final layout in UiLayout.values) {
      testWidgets('${layout.name}: pasting 1500 characters keeps 1000; 1000 are saved',
          (tester) async {
        await openApp(tester, layout: layout, seed: () async {
          await BackendServices.settings.setSetting(SettingKey.showDescriptionInPdf, 'true');
        });
        await openNewInvoice(tester, layout);
        if (layout == UiLayout.modern) {
          await tester.ensureVisible(find.byKey(const ValueKey('modernCustomItem')));
          await tester.tap(find.byKey(const ValueKey('modernCustomItem')));
        } else {
          await tester.tap(find.text('Custom item (Ctrl+M)'));
        }
        await tester.pumpAndSettle();
        final dlg = find.byType(AlertDialog);
        Finder field(String label) =>
            find.descendant(of: dlg, matching: find.widgetWithText(TextField, label));
        await tester.enterText(field('Item Name'), 'Engraving');
        await tester.enterText(field('Unit Price'), '250');
        final desc = field('Description (optional)');
        expect(desc, findsOneWidget);
        expect(tester.widget<TextField>(desc).maxLength, 1000);
        final long = List.generate(300, (i) => 'abcd${i % 10}').join(); // 1500 chars
        expect(long.length, 1500);
        await tester.enterText(desc, long);
        await tester.pump();
        expect(textOf(tester, desc), long.substring(0, 1000));
        await tester.tap(find.descendant(of: dlg, matching: find.text('Add')).last);
        await settle(tester);
        expect(dlg, findsNothing);

        await create(tester, layout);
        expect(tester.takeException(), isNull);
        final inv = await onlyInvoice(tester);
        expect(inv.items.single.product.name, 'Engraving');
        expect(inv.items.single.description, long.substring(0, 1000));
      }, timeout: const Timeout(Duration(minutes: 2)));
    }
  });

  // ════════════════════════════════════════════════════════════════════════
  group('4. Barcode / SKU search adds the exact SKU', () {
    const code = '8901234567890';

    Future<void> seedSku() async {
      // Sorted by name these all come before the scanned product, and the
      // first one also matches the code (its HSN contains it).
      await ProductService.insertProduct(prod('p1', 'A1 Partial Code', 10, hsn: '${code}1'));
      await ProductService.insertProduct(prod('p2', 'B1 Soap', 20, hsn: '3401'));
      await ProductService.insertProduct(prod('p3', 'C11 Shampoo', 30, hsn: '1111'));
      await ProductService.insertProduct(prod('sku', 'Zz Scanned Biscuit', 40, hsn: '1905'));
      await ProductService.upsertProductMetadata(
          ProductMetadata(productId: 'sku', skuCode: code));
    }

    Future<void> seedMany() async {
      // 36 partial matches (the code inside a longer HSN) that sort first,
      // more than the 30-row page, then the one with the exact SKU.
      for (var i = 0; i < 36; i++) {
        final n = i.toString().padLeft(2, '0');
        await ProductService.insertProduct(prod('bulk$n', 'Bulk $n', 5, hsn: '$code$n'));
      }
      await ProductService.insertProduct(prod('exact', 'Zz Exact Scan', 99, hsn: ''));
      await ProductService.upsertProductMetadata(
          ProductMetadata(productId: 'exact', skuCode: code));
    }

    for (final layout in UiLayout.values) {
      testWidgets('${layout.name}: scanning the SKU adds that product, not a partial match',
          (tester) async {
        await openApp(tester, layout: layout, seed: seedSku);
        await openNewInvoice(tester, layout);
        await addItem(tester, code);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Zz Scanned Biscuit'), findsWidgets);
        await create(tester, layout);
        final inv = await onlyInvoice(tester);
        expect(inv.items.map((i) => i.product.id).toList(), ['sku']);
      }, timeout: const Timeout(Duration(minutes: 2)));

      testWidgets('${layout.name}: the exact SKU wins even behind 36 partial matches',
          (tester) async {
        await openApp(tester, layout: layout, seed: seedMany);
        // The repository itself puts the exact SKU first.
        final page = await db(tester,
            () => ProductService.getProductsPaginated(offset: 0, limit: 30, query: code));
        expect(page, hasLength(30));
        expect(page.first.id, 'exact');

        await openNewInvoice(tester, layout);
        await addItem(tester, code);
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Zz Exact Scan'), findsWidgets);
        await create(tester, layout);
        final inv = await onlyInvoice(tester);
        expect(inv.items.map((i) => i.product.id).toList(), ['exact']);
        expect(inv.items.single.effectivePrice, 99);
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  });

  // ════════════════════════════════════════════════════════════════════════
  group('5. Standard layout product dropdown', () {
    testWidgets('typing shows the list; a slow mouse click on a row adds the item',
        (tester) async {
      await openApp(tester, layout: UiLayout.standard, seed: () async {
        await ProductService.insertProduct(prod('a', 'Almond Cookies', 60));
        await ProductService.insertProduct(prod('b', 'Butter Cookies', 45));
      });
      await openNewInvoice(tester, UiLayout.standard);
      await tester.tap(searchBox);
      await tester.pump();
      await tester.enterText(searchBox, 'Cookies');
      await settle(tester);
      final row = find.descendant(of: find.byType(ListTile), matching: find.text('Butter Cookies'));
      expect(row, findsOneWidget, reason: 'the dropdown lists the matches');
      expect(find.descendant(of: find.byType(ListTile), matching: find.text('Almond Cookies')),
          findsOneWidget);

      // A mouse click held for 300 ms: the press must not close the list
      // (the field loses focus on a press outside its tap region).
      final g = await tester.startGesture(tester.getCenter(row), kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await settle(tester);
      final dialog = find.byType(AlertDialog);
      expect(dialog, findsOneWidget, reason: 'the add prompt for the clicked row');
      await tester.tap(find.descendant(of: dialog, matching: find.text('Add')).last);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.descendant(of: find.byType(ListTile), matching: find.text('Almond Cookies')),
          findsNothing, reason: 'the list closed');

      await create(tester, UiLayout.standard);
      final inv = await onlyInvoice(tester);
      expect(inv.items.map((i) => i.product.id).toList(), ['b']);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  // ════════════════════════════════════════════════════════════════════════
  group('6. Extra charge Amount ignores letters (Modern)', () {
    testWidgets('letters are dropped; digits, "." and "-" stay; saved as a number',
        (tester) async {
      await openApp(tester, seed: () async {
        await ProductService.insertProduct(prod('box', 'Gift Box', 100));
      });
      await openNewInvoice(tester, UiLayout.modern);
      await addItem(tester, 'Gift Box');
      final amount = await addChargeRow(tester);
      await tester.enterText(amount, 'abc');
      await tester.pump();
      expect(textOf(tester, amount), '');
      await typeChars(tester, amount, 'abc');
      expect(textOf(tester, amount), '');
      await tester.enterText(amount, '');
      await tester.enterText(amount, '2a5b.c5');
      await tester.pump();
      expect(textOf(tester, amount), '25.5');
      await tester.enterText(amount, '-1x2');
      await tester.pump();
      expect(textOf(tester, amount), '-12');
      await tester.enterText(amount, '₹ 30 rs');
      await tester.pump();
      expect(textOf(tester, amount), '30');
      await create(tester, UiLayout.modern);
      expect(tester.takeException(), isNull);
      final inv = await onlyInvoice(tester);
      expect(inv.additionalCosts.map((c) => c.amount).toList(), [30.0]);
    }, timeout: const Timeout(Duration(minutes: 2)));
  });
}
