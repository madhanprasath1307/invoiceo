// Release QA for the 1.0.15 list / import / number fixes, end to end on the
// REAL screens (Modern layout unless noted, Standard where it differs),
// each test on a fresh, empty database.
//
//  - Customer CSV overwrite keeps saved values for columns the file lacks;
//    a customer repeated in one file (or matching one saved customer twice)
//    is imported once.
//  - Product CSV: a name repeated in one file, a too-large price, and a bad
//    row that must not claim the name of a later good row.
//  - Invoices list search finds the bill number; the invoice CSV export,
//    "Download PDFs by range" and every report use the bill number, not the
//    internal id.
//  - Customers "ID (newest first)" follows the order customers were added.
//  - The invoice details dialog shows the same rows as the PDF and adds up.
//
// A test that shows a real app bug is kept with `skip: 'BUG: ...'` so the
// suite stays green; the bug is described in the skip reason.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/customer_service.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/invoice_service.dart';
import 'package:invoiceo/database/payment_service.dart';
import 'package:invoiceo/database/product_service.dart';
import 'package:invoiceo/database/report_service.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/layouts/ui_layout.dart';
import 'package:invoiceo/models/additional_cost.dart';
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
import 'package:invoiceo/screens/dashboard_screen.dart';
import 'package:invoiceo/services/backend_services.dart';
import 'package:invoiceo/services/export_service.dart';
import 'package:invoiceo/services/invoice_pdf_services.dart';

/// Hands the import screens a CSV file instead of opening the OS dialog, and
/// "saves" exports to a known path.
class _FakePicker extends FilePicker {
  String? path;
  String? saveTo;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    final p = path;
    if (p == null) return null;
    return FilePickerResult(
        [PlatformFile(path: p, name: p.split('/').last, size: File(p).lengthSync())]);
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    final dir = saveTo;
    return dir == null ? null : '$dir/${fileName ?? 'export'}';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  var dbCounter = 0;
  final picker = _FakePicker();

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
    tmp = Directory.systemTemp.createTempSync('invoiceo_e2e_1015_lists');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tmp.path);
    FilePicker.platform = picker;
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
    picker.path = null;
    picker.saveTo = null;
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
      await DatabaseHelper().switchToFile('e2e_1015_lists_${dbCounter++}.db');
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

  /// A fresh database for the plain (real async) service tests.
  Future<void> freshDb() async {
    await DatabaseHelper().switchToFile('e2e_1015_lists_${dbCounter++}.db');
  }

  Future<void> nav(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(ValueKey('modernNav_$label')));
    await settle(tester);
  }

  /// Standard layout: the left navigation item with [icon].
  Future<void> navStandard(WidgetTester tester, IconData icon) async {
    await tester.tap(find.byIcon(icon).first);
    await settle(tester);
  }

  // Sync: real file IO never completes inside testWidgets' fake clock.
  String writeCsv(String name, String content) {
    final f = File('${tmp.path}/$name');
    f.writeAsBytesSync(utf8.encode(content));
    return f.path;
  }

  /// Picks [csv] on the open Customers / Products page (Modern) and returns
  /// with the import preview dialog open.
  Future<void> importCsv(WidgetTester tester, String importKey, String name, String csv) async {
    picker.path = writeCsv(name, csv);
    await tester.tap(find.byKey(ValueKey(importKey)));
    await settle(tester);
    await tester.tap(find.text('Choose File'));
    await settle(tester);
    expect(find.text('Import Preview'), findsOneWidget, reason: 'the import preview dialog');
  }

  Product prod(String id, String name, double price,
          {double stock = 100, int tax = 0, bool incl = false}) =>
      Product(
          id: id,
          name: name,
          description: '',
          price: price,
          stock: stock,
          hsncode: '',
          tax_rate: tax,
          unlimitedStock: false,
          priceIncludesTax: incl,
          purchasePrice: 0,
          type: 'product',
          unit: '');

  Customer cust(String id, String name, {String email = '', String phone = ''}) =>
      Customer(id: id, name: name, email: email, phone: phone, address: '', gstin: '');

  final soap = prod('soap', 'Soap', 40);

  Invoice bill(String id, String? number, Customer c,
          {DateTime? date, DateTime? due, double qty = 1}) =>
      Invoice(
          id: id,
          invoiceNumber: number,
          type: 'Invoice',
          customer: c,
          items: [InvoiceItem(product: soap, quantity: qty)],
          date: date ?? DateTime.now(),
          dueDate: due,
          currencySymbol: 'Rs.');

  // ════════════════════════════════════════════════════════════════════════
  group('Customer CSV import (Modern Customers page)', () {
    final arun = Customer(
        id: 'c-arun',
        name: 'Arun Kumar',
        email: 'arun@x.in',
        phone: '9000000001',
        address: '12 Bazaar St',
        gstin: '29AAAAA0000A1Z5',
        businessName: 'Arun Traders');

    testWidgets('overwrite with only name,email,phone keeps the saved address, GSTIN and '
        'business name', (tester) async {
      await openApp(tester, seed: () => CustomerService.insertCustomer(arun));
      await nav(tester, 'Customers');
      await importCsv(tester, 'modernCustomerImport', 'cust_overwrite.csv',
          'name,email,phone\nArun K (new),arun@x.in,9000000001\n');
      expect(find.text('1 duplicate'), findsOneWidget);
      expect(find.text('0 new'), findsOneWidget);
      await tester.tap(find.text('Overwrite All'));
      await tester.pump();
      await tester.tap(find.text('Import 1'));
      await settle(tester);
      expect(tester.takeException(), isNull);

      final all = await db(tester, CustomerService.getAllCustomers);
      expect(all, hasLength(1));
      final c = all.single;
      expect(c.id, 'c-arun');
      expect(c.name, 'Arun K (new)');
      expect(c.email, 'arun@x.in');
      expect(c.phone, '9000000001');
      expect(c.address, '12 Bazaar St', reason: 'no address column: the saved one is kept');
      expect(c.gstin, '29AAAAA0000A1Z5', reason: 'no tax_number column');
      expect(c.businessName, 'Arun Traders', reason: 'no business_name column');
    });

    testWidgets('the same customer twice in one file (same email) is imported once',
        (tester) async {
      await openApp(tester);
      await nav(tester, 'Customers');
      await importCsv(tester, 'modernCustomerImport', 'cust_dupe.csv',
          'name,email,phone\n'
          'Ravi,ravi@x.in,9000000003\n'
          'Selvi,selvi@x.in,9000000004\n'
          'Ravi Again,RAVI@x.in,\n');
      expect(find.text('2 new'), findsOneWidget);
      expect(find.textContaining('Row 4: same as row 2 in this file — skipped'), findsOneWidget);
      await tester.tap(find.text('Import 2'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      final all = await db(tester, CustomerService.getAllCustomers);
      expect(all.map((c) => c.name).toList()..sort(), ['Ravi', 'Selvi']);
    });

    testWidgets('two rows matching ONE saved customer (by email, then by phone): only the '
        'first overwrites, the second is skipped', (tester) async {
      await openApp(tester, seed: () => CustomerService.insertCustomer(arun));
      await nav(tester, 'Customers');
      await importCsv(tester, 'modernCustomerImport', 'cust_two_keys.csv',
          'name,email,phone\n'
          'Arun By Email,arun@x.in,\n'
          'Arun By Phone,,9000000001\n');
      expect(find.text('1 duplicate'), findsOneWidget);
      expect(find.textContaining('Row 3: same as row 2 in this file — skipped'), findsOneWidget);
      await tester.tap(find.text('Overwrite All'));
      await tester.pump();
      await tester.tap(find.text('Import 1'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      final all = await db(tester, CustomerService.getAllCustomers);
      expect(all, hasLength(1));
      expect(all.single.name, 'Arun By Email');
      expect(all.single.address, '12 Bazaar St');
      expect(all.single.phone, '9000000001', reason: 'a blank phone cell keeps the saved phone');
    });

    testWidgets('overwrite: a blank cell keeps the saved value, a filled cell updates it',
        (tester) async {
      await openApp(tester, seed: () => CustomerService.insertCustomer(arun));
      await nav(tester, 'Customers');
      await importCsv(tester, 'modernCustomerImport', 'cust_blanks.csv',
          'name,email,phone,address,tax_number,business_name\n'
          'Arun Kumar,arun@x.in,,5 New Road,,\n'
          'Meena,meena@x.in,,,,\n');
      expect(find.text('1 duplicate'), findsOneWidget);
      expect(find.text('1 new'), findsOneWidget);
      await tester.tap(find.text('Overwrite All'));
      await tester.pump();
      await tester.tap(find.text('Import 2'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      final all = await db(tester, CustomerService.getAllCustomers);
      expect(all, hasLength(2));
      final a = all.singleWhere((c) => c.id == 'c-arun');
      expect(a.address, '5 New Road', reason: 'a filled cell updates');
      expect(a.phone, '9000000001', reason: 'blank phone cell: kept');
      expect(a.gstin, '29AAAAA0000A1Z5', reason: 'blank tax_number cell: kept');
      expect(a.businessName, 'Arun Traders', reason: 'blank business_name cell: kept');
      final m = all.singleWhere((c) => c.name == 'Meena');
      expect(m.phone, '', reason: 'a new customer imports blanks as blank');
      expect(m.address, '');
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Product CSV import (Modern Products page)', () {
    testWidgets('a name repeated in the file, a too-large price, and a bad row before a good '
        'row of the same name', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_checks.csv',
          'name,price,stock\n'
          'Tea,10,5\n' // row 2
          'tea,12,6\n' // row 3: same as row 2
          'Gold,12345678901,1\n' // row 4: too large
          'Sugar,abc,1\n' // row 5: invalid price
          'Sugar,45,10\n'); // row 6: imported
      expect(find.text('2 new'), findsOneWidget);
      expect(find.textContaining('Row 3: same as row 2 in this file — skipped'), findsOneWidget);
      expect(find.textContaining('Row 4: price "12345678901" is too large — skipped'),
          findsOneWidget);
      expect(find.textContaining('Row 5: invalid price "abc" — skipped'), findsOneWidget);
      expect(find.textContaining('Row 6:'), findsNothing,
          reason: 'the rejected row 5 must not claim the name "Sugar"');
      await tester.tap(find.text('Import 2'));
      await settle(tester);
      expect(tester.takeException(), isNull);

      final all = await db(tester, ProductService.getAllProducts);
      expect(all.map((p) => p.name).toList()..sort(), ['Sugar', 'Tea']);
      expect(all.singleWhere((p) => p.name == 'Tea').price, 10, reason: 'the first row wins');
      expect(all.singleWhere((p) => p.name == 'Tea').stock, 5);
      final sugar = all.singleWhere((p) => p.name == 'Sugar');
      expect(sugar.price, 45);
      expect(sugar.stock, 10);
    });

    testWidgets('overwrite: blank cells keep the saved stock, tax, price, HSN and SKU; '
        'filled cells update; a new product gets the defaults', (tester) async {
      final rice = Product(
          id: 'p-rice',
          name: 'Basmati Rice',
          description: 'Long grain',
          price: 120,
          stock: 50,
          hsncode: '1006',
          tax_rate: 5,
          unlimitedStock: false,
          priceIncludesTax: true,
          purchasePrice: 95,
          defaultDiscount: 2,
          type: 'product',
          unit: 'kg');
      final salt = prod('p-salt', 'Salt', 20, stock: 30, tax: 12);
      await openApp(tester, seed: () async {
        await ProductService.insertProduct(rice);
        await ProductService.insertProduct(salt);
        await ProductService.upsertProductMetadata(
            ProductMetadata(productId: 'p-rice', skuCode: 'RICE-1', batchNumber: 'B7'));
      });
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_blanks.csv',
          'name,price,stock,tax_rate,purchase_price,default_discount,price_includes_tax,'
          'hsn_code,description,unit,sku_code,batch_number\n'
          'Basmati Rice,130,,,,,,,,,,B8\n'
          'Salt,,45,,,,,,,,,\n'
          'Dal,80,,,,,,,,,,\n');
      expect(find.text('2 duplicates'), findsOneWidget);
      expect(find.text('1 new'), findsOneWidget);
      await tester.tap(find.text('Overwrite All'));
      await tester.pump();
      await tester.tap(find.text('Import 3'));
      await settle(tester);
      expect(tester.takeException(), isNull);

      final all = await db(tester, ProductService.getAllProducts);
      expect(all, hasLength(3));
      final r = all.singleWhere((p) => p.id == 'p-rice');
      expect(r.price, 130, reason: 'a filled cell updates');
      expect(r.stock, 50, reason: 'blank stock: kept, not 0');
      expect(r.tax_rate, 5, reason: 'blank tax: kept, not 0%');
      expect(r.purchasePrice, 95);
      expect(r.defaultDiscount, 2);
      expect(r.priceIncludesTax, isTrue, reason: 'blank price_includes_tax: kept, not No');
      expect(r.hsncode, '1006');
      expect(r.description, 'Long grain');
      expect(r.unit, 'kg');
      final meta = await db(tester, () => ProductService.getProductMetadata('p-rice'));
      expect(meta?.skuCode, 'RICE-1', reason: 'blank sku_code: kept');
      expect(meta?.batchNumber, 'B8', reason: 'a filled cell updates');

      final s2 = all.singleWhere((p) => p.id == 'p-salt');
      expect(s2.price, 20, reason: 'blank price on a saved product: kept, not an error');
      expect(s2.stock, 45);
      expect(s2.tax_rate, 12);

      final dal = all.singleWhere((p) => p.name == 'Dal');
      expect(dal.price, 80);
      expect(dal.stock, 0, reason: 'a new product: blank is the default');
      expect(dal.tax_rate, 0);
      expect(dal.hsncode, '');
    });

    testWidgets('a new product still needs a price', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_noprice.csv',
          'name,price,stock\nTea,,5\nSugar,45,10\n');
      expect(find.textContaining('Row 2: invalid price'), findsOneWidget);
      expect(find.text('1 new'), findsOneWidget);
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  // Files saved from Excel in other ways (a customer's tab file showed
  // "CSV missing required column: name"), and numbers typed with units.
  group('CSV files from Excel (tab, ; and typed numbers)', () {
    testWidgets('a tab file with units in stock, "1,290.00" costs, a "3/F" price, '
        'a blank row and an empty last column imports, with notes', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_tabs.csv',
          'name\thsn_code\tprice\tstock\tpurchase_price\tunit\tunlimited_stock\t\r\n'
          'RR WIRE .75\t8544\t1390\t5.00 COI\t"1,290.00"\tCOI\t0\t\r\n' // row 2
          'SWITCH 6A\t\t45\t203 PCS\t31.2.00\tPCS\t0\t\r\n' // row 3
          '\t\t\t\t\t\t\t\r\n' // row 4: blank
          'HOLDER\t\t3/F\t10\t\t\t0\t\r\n' // row 5: price not guessed
          'TAPE\t\t20\tPCS\t12\t\t0\t\r\n'); // row 6: stock has no number
      expect(find.text('3 new'), findsOneWidget);
      expect(find.textContaining('Row 4'), findsNothing, reason: 'a blank row is no error');
      expect(find.textContaining('Row 5: invalid price "3/F" — skipped'), findsOneWidget);
      expect(find.text('Imported, but please check these numbers:'), findsOneWidget);
      expect(find.textContaining('Row 2:'), findsNothing,
          reason: '"5.00 COI" (a unit) and "1,290.00" are ordinary numbers');
      expect(find.textContaining('Row 3: stock'), findsNothing, reason: '"203 PCS" is 203');
      expect(find.textContaining('Row 3: purchase_price "31.2.00" read as 31.2'), findsOneWidget);
      expect(find.textContaining('Row 6: stock "PCS" is not a number, so it was not read'),
          findsOneWidget);
      await tester.tap(find.text('Import 3'));
      await settle(tester);
      expect(tester.takeException(), isNull);

      final all = await db(tester, ProductService.getAllProducts);
      expect(all.map((p) => p.name).toList()..sort(), ['RR WIRE .75', 'SWITCH 6A', 'TAPE']);
      final wire = all.singleWhere((p) => p.name == 'RR WIRE .75');
      expect(wire.price, 1390);
      expect(wire.stock, 5);
      expect(wire.purchasePrice, 1290);
      expect(wire.hsncode, '8544');
      expect(wire.unit, 'COI');
      expect(wire.unlimitedStock, isFalse);
      expect(all.singleWhere((p) => p.name == 'SWITCH 6A').purchasePrice, 31.2);
      expect(all.singleWhere((p) => p.name == 'TAPE').stock, 0);
    });

    testWidgets('a ; file (12,50 for 12.5) imports', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_semicolon.csv',
          'name;price;stock;tax_rate\nTea;12,50;3;18%\nCoin;1000;1;2,5\n');
      expect(find.text('2 new'), findsOneWidget);
      expect(find.text('Imported, but please check these numbers:'), findsNothing);
      await tester.tap(find.text('Import 2'));
      await settle(tester);
      final all = await db(tester, ProductService.getAllProducts);
      expect(all.singleWhere((p) => p.name == 'Coin').tax_rate, 2.5);
      final tea = all.singleWhere((p) => p.name == 'Tea');
      expect(tea.price, 12.5);
      expect(tea.stock, 3);
      expect(tea.tax_rate, 18);
    });

    testWidgets('a file with products and a service says how many of each, '
        'and where the service is listed', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_mixed_types.csv',
          'name,price,type\nTea,10,product\nCoffee,12,\nAnnual Support,4999,service\n');
      expect(find.text('3 new'), findsOneWidget);
      expect(find.text('Will import 2 products and 1 service.'), findsOneWidget);
      expect(find.text('Services are listed on the Services page.'), findsOneWidget);
      await tester.tap(find.text('Import 3'));
      await settle(tester);
      expect(
          find.text('Imported 2 products and 1 service successfully! '
              'Services are listed on the Services page.'),
          findsOneWidget);
      final all = await db(tester, ProductService.getAllProducts);
      expect(all.singleWhere((p) => p.name == 'Annual Support').type, 'service');
      expect(all.where((p) => p.type == 'product').length, 2);
    });

    testWidgets('a service in the duplicates list on the Products page is tagged',
        (tester) async {
      await openApp(tester, seed: () async {
        await ProductService.insertProduct(prod('p-tea', 'Tea', 10));
        await ProductService.insertProduct(Product(
            id: 's-sup', name: 'Annual Support', description: '', price: 4999,
            stock: 0, hsncode: '998314', tax_rate: 18, unlimitedStock: true,
            priceIncludesTax: false, purchasePrice: 0, type: 'service', unit: ''));
      });
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_dup_types.csv',
          'name,price,type\nTea,11,product\nAnnual Support,5000,service\n');
      expect(find.text('2 duplicates'), findsOneWidget);
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.text('Service')), findsOneWidget,
          reason: 'only the service row is tagged');
      expect(find.descendant(of: dialog, matching: find.text('Product')), findsNothing);
    });

    testWidgets('a products-only file keeps the usual wording', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_only.csv',
          'name,price\nTea,10\n');
      expect(find.text('Will import 1 product.'), findsOneWidget);
      expect(find.text('Services are listed on the Services page.'), findsNothing);
      await tester.tap(find.text('Import 1'));
      await settle(tester);
      expect(find.text('Imported 1 product successfully!'), findsOneWidget);
    });

    testWidgets('a normal comma file with commas inside quotes is read as before',
        (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_comma.csv',
          'name,price,description,hsn_code\n"Wire, red",10,"0.5 watt; pink, green",0401\n');
      expect(find.text('1 new'), findsOneWidget);
      await tester.tap(find.text('Import 1'));
      await settle(tester);
      final w = (await db(tester, ProductService.getAllProducts)).single;
      expect(w.name, 'Wire, red');
      expect(w.description, '0.5 watt; pink, green');
      expect(w.hsncode, '0401', reason: 'the leading 0 is kept');
    });

    testWidgets('overwrite: a stock with no number keeps the saved stock', (tester) async {
      await openApp(tester, seed: () async {
        await ProductService.insertProduct(prod('p-tea', 'Tea', 10, stock: 40));
      });
      await nav(tester, 'Products');
      await importCsv(tester, 'modernProductImport', 'prod_keep.csv',
          'name\tprice\tstock\nTea\t11\tN/A\n');
      expect(find.textContaining('Row 2: stock "N/A" is not a number'), findsOneWidget);
      await tester.tap(find.text('Overwrite All'));
      await tester.pump();
      await tester.tap(find.text('Import 1'));
      await settle(tester);
      final tea = (await db(tester, ProductService.getAllProducts)).single;
      expect(tea.price, 11);
      expect(tea.stock, 40, reason: 'not wiped to 0');
    });

    testWidgets('a title row above the column names: a window shows what the first row has',
        (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      picker.path = writeCsv('prod_title.csv',
          'LUCKY ELECTRICALS STOCK LIST,,\nname,price,stock\nTea,10,5\n');
      await tester.tap(find.byKey(const ValueKey('modernProductImport')));
      await settle(tester);
      await tester.tap(find.text('Choose File'));
      await settle(tester);
      expect(find.text("Can't read the columns of this file"), findsOneWidget);
      expect(find.text('CSV missing required column: "name"'), findsOneWidget);
      expect(find.text('The first row of your file has:'), findsOneWidget);
      expect(find.text('LUCKY ELECTRICALS STOCK LIST'), findsOneWidget);
      expect(find.textContaining('CSV UTF-8 (Comma delimited) (*.csv)'), findsWidgets);
      await tester.tap(find.text('OK'));
      await settle(tester);
      expect(find.text("Can't read the columns of this file"), findsNothing);
      expect(await db(tester, ProductService.getAllProducts), isEmpty);
    });

    testWidgets('the Import window tells how to save from Excel', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      await tester.tap(find.byKey(const ValueKey('modernProductImport')));
      await settle(tester);
      expect(
          find.text('From Excel: File > Save As > Save as type '
              '"CSV UTF-8 (Comma delimited) (*.csv)".'),
          findsOneWidget);
    });

    testWidgets('customers: a tab file imports, phone keeps its leading 0', (tester) async {
      await openApp(tester);
      await nav(tester, 'Customers');
      await importCsv(tester, 'modernCustomerImport', 'cust_tabs.csv',
          'name\tphone\taddress\r\nRavi Stores\t09876543210\tMain Rd, Pune\r\n\t\t\r\n');
      expect(find.text('1 new'), findsOneWidget);
      expect(find.textContaining('Row 3'), findsNothing, reason: 'a blank row is no error');
      await tester.tap(find.text('Import 1'));
      await settle(tester);
      final c = (await db(tester, CustomerService.getAllCustomers)).single;
      expect(c.name, 'Ravi Stores');
      expect(c.phone, '09876543210');
      expect(c.address, 'Main Rd, Pune');
    });

    testWidgets('a UTF-16 "Unicode Text" file from Excel imports', (tester) async {
      await openApp(tester);
      await nav(tester, 'Products');
      final units = 'name\tprice\r\nचाय पत्ती\t120\r\n'.codeUnits;
      final f = File('${tmp.path}/prod_utf16.csv')
        ..writeAsBytesSync([0xFF, 0xFE, for (final u in units) ...[u & 0xFF, u >> 8]]);
      picker.path = f.path;
      await tester.tap(find.byKey(const ValueKey('modernProductImport')));
      await settle(tester);
      await tester.tap(find.text('Choose File'));
      await settle(tester);
      expect(find.text('1 new'), findsOneWidget);
      await tester.tap(find.text('Import 1'));
      await settle(tester);
      final p = (await db(tester, ProductService.getAllProducts)).single;
      expect(p.name, 'चाय पत्ती');
      expect(p.price, 120);
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Invoices list search by the bill number', () {
    Future<void> seedTwo() async {
      await ProductService.insertProduct(soap);
      await InvoiceService.insertInvoice(
          bill('abc-123', '00000007', cust('c1', 'Seven Stores')));
      await InvoiceService.insertInvoice(
          bill('xyz-999', '00000008', cust('c2', 'Eight Mart')));
    }

    final searchBox = find.byWidgetPredicate((w) =>
        w is TextField && w.decoration?.hintText == 'Search by Invoice ID or Customer Name…');

    testWidgets('Modern: "00000007" shows only that bill (its id is "abc-123")', (tester) async {
      await openApp(tester, seed: seedTwo);
      await nav(tester, 'Invoices');
      expect(find.byKey(const ValueKey('rowMenu_abc-123')), findsOneWidget);
      expect(find.byKey(const ValueKey('rowMenu_xyz-999')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('modernListSearch')), '00000007');
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      expect(find.byKey(const ValueKey('rowMenu_abc-123')), findsOneWidget);
      expect(find.byKey(const ValueKey('rowMenu_xyz-999')), findsNothing);
      expect(find.text('Seven Stores'), findsWidgets);
      expect(find.text('Eight Mart'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Standard: "00000007" shows only that bill', (tester) async {
      await openApp(tester, layout: UiLayout.standard, seed: seedTwo);
      await navStandard(tester, Icons.receipt_long_outlined);
      expect(searchBox, findsOneWidget);
      expect(find.text('Seven Stores'), findsWidgets);
      expect(find.text('Eight Mart'), findsWidgets);
      await tester.enterText(searchBox, '00000007');
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      expect(find.text('Seven Stores'), findsWidgets);
      expect(find.text('Eight Mart'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('InvoiceService: the search matches invoice_number and custom number, not only id',
        () async {
      await freshDb();
      await seedTwo();
      final hits = await InvoiceService.getInvoicesPaginated(
          searchQuery: '00000007', filterType: 'Invoice');
      expect(hits.map((i) => i.id), ['abc-123']);
      expect(await InvoiceService.getInvoiceCount(searchQuery: '00000007', filterType: 'Invoice'), 1);
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Bill number in exports', () {
    test('invoice CSV export: the ID column is the bill number (legacy rows: the id)', () async {
      await freshDb();
      final dir = Directory('${tmp.path}/csv_${dbCounter++}')..createSync();
      picker.saveTo = dir.path;
      final c = cust('c1', 'Arun');
      final path = await ExportService.exportInvoicesToCsv([
        bill('int-2', '00000012', c),
        bill('int-1', '00000011', c),
        bill('00000099', null, c), // legacy: no invoice_number
      ]);
      expect(path, isNotNull);
      var text = utf8.decode(File(path!).readAsBytesSync());
      if (text.startsWith('﻿')) text = text.substring(1);
      final lines = const LineSplitter().convert(text).where((l) => l.isNotEmpty).toList();
      expect(lines.first.split(',').first.replaceAll('"', ''), 'Invoice ID');
      final firstCol = lines.skip(1).map((l) => l.split(',').first.replaceAll('"', '')).toList();
      expect(firstCol.toSet(), {'00000011', '00000012', '00000099'});
      expect(text, isNot(contains('int-1')));
      expect(text, isNot(contains('int-2')));
    });

    test('"Download PDFs by range": Invoice # from/to uses the bill number', () async {
      await freshDb();
      await ProductService.insertProduct(soap);
      final c = cust('c1', 'Arun');
      // ids and numbers deliberately disagree.
      await InvoiceService.insertInvoice(bill('a-100', '00000007', c));
      await InvoiceService.insertInvoice(bill('00000003', '00000008', c));
      await InvoiceService.insertInvoice(bill('00000007', '00000001', c));
      await InvoiceService.insertInvoice(bill('00000008', '00000002', c));

      final got = await InvoiceService.getInvoicesForExport(
          fromId: 7, toId: 8, filterType: 'Invoice');
      expect(got.map((i) => i.id).toSet(), {'a-100', '00000003'});
      expect(got.map((i) => i.invoiceNumber).toSet(), {'00000007', '00000008'});
      expect(
          await InvoiceService.countInvoicesForExport(fromId: 7, toId: 8, filterType: 'Invoice'),
          2);
      final low = await InvoiceService.getInvoicesForExport(fromId: 1, toId: 2, filterType: 'Invoice');
      expect(low.map((i) => i.id).toSet(), {'00000007', '00000008'});
      expect(await InvoiceService.countInvoicesForExport(fromId: 9, filterType: 'Invoice'), 0);
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Customers "ID (newest first)" (UUID ids)', () {
    // Added in this order; ids sort the other way and names differ again.
    final added = [
      cust('f0000000-0000-4000-8000-000000000001', 'Bala Oldest', phone: '9000000011'),
      cust('a0000000-0000-4000-8000-000000000002', 'Anu Middle', phone: '9000000012'),
      cust('50000000-0000-4000-8000-000000000003', 'Devi Newest', phone: '9000000013'),
    ];
    Future<void> seedCustomers() async {
      for (final c in added) {
        await CustomerService.insertCustomer(c);
      }
    }

    test('CustomerService: id sort follows the order customers were added', () async {
      await freshDb();
      await seedCustomers();
      final newest = await CustomerService.getCustomerListPage(
          offset: 0, limit: 10, orderBy: 'id', ascending: false);
      expect(newest.map((c) => c.name), ['Devi Newest', 'Anu Middle', 'Bala Oldest']);
      final oldest = await CustomerService.getCustomerListPage(
          offset: 0, limit: 10, orderBy: 'id', ascending: true);
      expect(oldest.map((c) => c.name), ['Bala Oldest', 'Anu Middle', 'Devi Newest']);
      final ids = await CustomerService.getCustomerListIds(orderBy: 'id', ascending: false);
      expect(ids, added.reversed.map((c) => c.id).toList());
      // An edit does not move a customer.
      await CustomerService.updateCustomer(Customer(
          id: added.first.id, name: 'Bala Oldest', email: 'b@x.in',
          phone: '9000000011', address: 'new', gstin: ''));
      final again = await CustomerService.getCustomerListPage(
          offset: 0, limit: 10, orderBy: 'id', ascending: false);
      expect(again.last.name, 'Bala Oldest');
    });

    testWidgets('Standard Customers page: Sort → ID (newest first) shows the newest first',
        (tester) async {
      await openApp(tester, layout: UiLayout.standard, seed: seedCustomers);
      await navStandard(tester, Icons.people_outline);
      double y(String name) => tester.getTopLeft(find.text(name).first).dy;
      // Default sort is by name.
      expect(y('Anu Middle'), lessThan(y('Bala Oldest')));
      await tester.tap(find.byTooltip('Sort').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('ID (newest first)').last);
      await tester.pumpAndSettle();
      await settle(tester);
      expect(find.text('Sort: ID (newest first)'), findsOneWidget);
      expect(y('Devi Newest'), lessThan(y('Anu Middle')));
      expect(y('Anu Middle'), lessThan(y('Bala Oldest')));
      expect(tester.takeException(), isNull);
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Reports show the bill number, not the internal id', () {
    final kumar = cust('c-kumar', 'Kumar Stores', phone: '9000000042');
    final today = DateTime.now();
    final from = today.subtract(const Duration(days: 30));
    final to = today.add(const Duration(days: 1));

    Future<void> seedReport() async {
      await ProductService.insertProduct(soap);
      await CustomerService.insertCustomer(kumar);
      final inv = bill('zz-internal-1', '00000042', kumar,
          qty: 5, due: today.add(const Duration(days: 7)));
      await InvoiceService.insertInvoice(inv);
      await PaymentService.addPayment(invoice: inv, amountPaid: 50, datePaid: today);
    }

    test('status rows, status CSV, aged receivables CSV and the customer statement', () async {
      await freshDb();
      await seedReport();
      final status = await ReportService.getInvoiceStatusList(from, to, currencyCode: 'INR');
      expect(status, hasLength(1));
      expect(status.single.id, 'zz-internal-1');
      expect(status.single.displayNumber, '00000042');
      final statusCsv = ReportService.exportInvoiceStatusCsv(status);
      expect(statusCsv, contains('00000042'));
      expect(statusCsv, isNot(contains('zz-internal-1')));

      final aged = await ReportService.getAgedReceivables(currencyCode: 'INR');
      expect(aged, hasLength(1));
      expect(aged.single.displayNumber, '00000042');
      expect(aged.single.outstanding, closeTo(150, 0.001));
      final agedCsv = ReportService.exportAgedReceivablesCsv(aged);
      expect(agedCsv, contains('00000042'));
      expect(agedCsv, isNot(contains('zz-internal-1')));

      final customers = await ReportService.getStatementCustomers(currencyCode: 'INR');
      final key = customers.singleWhere((c) => c.name == 'Kumar Stores').key;
      final statements = await ReportService.getCustomerStatements(key, from, to, currencyCode: 'INR');
      final lines = statements.single.lines;
      final invLine = lines.singleWhere((l) => l.type == 'Invoice');
      expect(invLine.reference, '00000042');
      final payLine = lines.singleWhere((l) => l.type == 'Payment');
      expect(payLine.description, contains('00000042'));
      expect(payLine.description, isNot(contains('zz-internal-1')));
      expect(ReportService.exportCustomerStatementsCsv(statements), contains('00000042'));
    });

    test('the customer statement never shows the internal id (payment reference)', () async {
      await freshDb();
      await seedReport();
      final customers = await ReportService.getStatementCustomers(currencyCode: 'INR');
      final key = customers.singleWhere((c) => c.name == 'Kumar Stores').key;
      final statements = await ReportService.getCustomerStatements(key, from, to, currencyCode: 'INR');
      final payLine = statements.single.lines.singleWhere((l) => l.type == 'Payment');
      expect(payLine.reference, '00000042-R1');
      expect(ReportService.exportCustomerStatementsCsv(statements), isNot(contains('zz-internal-1')));
    });

    testWidgets('Modern Reports → Invoice Status and Receivables show 00000042', (tester) async {
      await openApp(tester, seed: seedReport);
      await nav(tester, 'Reports');
      final sidebar = find.byKey(const ValueKey('reportsSidebarScroll'));
      Future<void> section(String label) async {
        final f = find.descendant(of: sidebar, matching: find.text(label));
        await tester.ensureVisible(f.first);
        await tester.tap(f.first);
        await settle(tester);
      }

      await section('Invoice Status');
      expect(find.text('00000042'), findsWidgets);
      expect(find.text('zz-internal-1'), findsNothing);
      await section('Receivables');
      expect(find.text('00000042'), findsWidgets);
      expect(find.text('zz-internal-1'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Payment receipt numbers follow the bill number', () {
    final kumar = cust('c-k2', 'Kumar', phone: '9000000099');
    final now = DateTime.now();

    Future<void> seed(List<Invoice> bills) async {
      await freshDb();
      await ProductService.insertProduct(soap);
      await CustomerService.insertCustomer(kumar);
      for (final b in bills) {
        await InvoiceService.insertInvoice(b);
      }
    }

    Future<List<String>> receipts(String invoiceId) async =>
        (await PaymentService.getPaymentsForInvoice(invoiceId))
            .map((p) => p.receiptNumber)
            .toList();

    /// A receipt saved before 1.0.15 (named after the internal id).
    Future<void> makeOld(String invoiceId, String receipt) async {
      final d = await DatabaseHelper().database;
      await d.rawUpdate('UPDATE invoice_payments SET receipt_number = ? WHERE invoice_id = ?',
          [receipt, invoiceId]);
    }

    test('a new bill: <bill number>-R1, then -R2', () async {
      final inv = bill('00000002', '00000001', kumar, qty: 5);
      await seed([inv]);
      await PaymentService.addPayment(invoice: inv, amountPaid: 50, datePaid: now);
      await PaymentService.addPayment(invoice: inv, amountPaid: 50, datePaid: now);
      expect(await receipts('00000002'), unorderedEquals(['00000001-R1', '00000001-R2']));
    });

    test('a bill paid before 1.0.15 keeps its old numbering', () async {
      final inv = bill('00000002', '00000001', kumar, qty: 5);
      await seed([inv]);
      await PaymentService.addPayment(invoice: inv, amountPaid: 50, datePaid: now);
      await makeOld('00000002', '00000002-R1');
      await PaymentService.addPayment(invoice: inv, amountPaid: 50, datePaid: now);
      expect(await receipts('00000002'), unorderedEquals(['00000002-R1', '00000002-R2']));
    });

    test('never repeats an old receipt number of another bill', () async {
      // Bill A (id 5, no. 3) was paid before 1.0.15: "00000005-R1".
      // Bill B is invoice no. 5: its first receipt must not be "00000005-R1".
      final a = bill('00000005', '00000003', kumar, qty: 5);
      final b = bill('00000008', '00000005', kumar, qty: 5);
      await seed([a, b]);
      await PaymentService.addPayment(invoice: a, amountPaid: 50, datePaid: now);
      await makeOld('00000005', '00000005-R1');
      await PaymentService.addPayment(invoice: b, amountPaid: 50, datePaid: now);
      expect(await receipts('00000008'), ['00000005-R2']);
      expect(await receipts('00000005'), ['00000005-R1'], reason: 'old receipt unchanged');
    });

    test('a bill showing a custom number uses it; a bill with no number uses the id', () async {
      final custom = bill('00000004', '00000004', kumar, qty: 5)
        ..hideInvoiceNumber = true
        ..customInvoiceNumber = 'AO/2026/15';
      final legacy = bill('00000009', null, kumar, qty: 5);
      await seed([custom, legacy]);
      await PaymentService.addPayment(invoice: custom, amountPaid: 50, datePaid: now);
      await PaymentService.addPayment(invoice: legacy, amountPaid: 50, datePaid: now);
      expect(await receipts('00000004'), ['AO/2026/15-R1']);
      expect(await receipts('00000009'), ['00000009-R1']);
    });

    test('Mark as paid and a payment split across bills follow the same rule', () async {
      final x = bill('00000020', '00000011', kumar, qty: 5);
      final y = bill('00000021', '00000012', kumar, qty: 5);
      final z = bill('00000022', '00000013', kumar, qty: 5);
      await seed([x, y, z]);
      await PaymentService.addPaymentBatch(invoices: [x], datePaid: now);
      await PaymentService.applyPaymentAcrossInvoices(
          allocations: [(invoice: y, amount: 50.0), (invoice: z, amount: 30.0)], datePaid: now);
      expect(await receipts('00000020'), ['00000011-R1']);
      expect(await receipts('00000021'), ['00000012-R1']);
      expect(await receipts('00000022'), ['00000013-R1']);
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Invoice details dialog', () {
    testWidgets('tax-inclusive discounted line + Packing 20 + invoice discount: every row is '
        'shown and the rows add up to the Total', (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final inv = Invoice(
        id: 'zz-internal-9',
        invoiceNumber: '00000009',
        type: 'Invoice',
        customer: cust('c1', 'Arun'),
        items: [
          // 118 incl. 18% x2 = 236, minus 6 -> 230 incl.
          InvoiceItem(product: prod('dal', 'Toor Dal', 118, tax: 18, incl: true), quantity: 2, discount: 6),
          InvoiceItem(product: prod('rice', 'Rice', 100, tax: 18), quantity: 1),
        ],
        date: DateTime(2026, 12, 1),
        taxMode: TaxMode.perItem,
        currencySymbol: 'Rs.',
        additionalCosts: const [AdditionalCost(label: 'Packing', amount: 20)],
        invoiceDiscountType: InvoiceDiscountType.percent,
        invoiceDiscountValue: 5,
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => InvoicePdfServices.showInvoiceDetails(context, inv),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Invoice #00000009'), findsOneWidget, reason: 'the bill number, not the id');

      /// The value text on the row whose label starts with [label].
      String valueOf(String label) {
        final labelText = find.byWidgetPredicate(
            (w) => w is Text && (w.data ?? '').startsWith(label));
        expect(labelText, findsOneWidget, reason: 'row "$label"');
        final row = find.ancestor(of: labelText, matching: find.byType(Row)).first;
        final texts = find.descendant(of: row, matching: find.byType(Text)).evaluate().toList();
        return (texts.last.widget as Text).data!;
      }

      int paise(String v) {
        final neg = v.startsWith('-');
        // "Rs. 1,234.50" / "-Rs. 5.08": the amount after the symbol.
        final m = RegExp(r'(\d[\d,]*\.\d{2})\s*$').firstMatch(v)!;
        final n = double.parse(m.group(1)!.replaceAll(',', ''));
        return (n * 100).round() * (neg ? -1 : 1);
      }

      final sub = paise(valueOf('Subtotal:'));
      final disc = paise(valueOf('Discount:'));
      final tax = paise(valueOf('Tax (per item):'));
      final packing = paise(valueOf('Packing:'));
      final extra = paise(valueOf('Extra Discount'));
      final total = paise(valueOf('Total:'));
      expect(valueOf('Discount:'), startsWith('-'));
      expect(valueOf('Extra Discount'), startsWith('-'));
      expect(packing, 2000);
      expect(sub, 30000, reason: 'before-tax gross: 200 (dal) + 100 (rice)');
      expect(disc, lessThan(0));
      expect(disc, isNot(-600), reason: 'the discount on the before-tax basis, not 6 incl. tax');
      expect(total, (inv.total * 100).round());
      expect(sub + disc + tax + packing + extra, total,
          reason: 'Subtotal - Discount + Tax + Packing - Extra Discount = Total');
      expect(tester.takeException(), isNull);
    });
  });
}
