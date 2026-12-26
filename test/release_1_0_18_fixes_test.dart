// The four 1.0.18 fixes, through the real screens and services:
//  * a decimal tax percent (2.5) is kept, everywhere it is typed or printed,
//  * Save Product with an empty box shows that box,
//  * company email and website print on Grid Classic and Compact,
//  * a damaged settings file no longer stops the app from opening.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/company_registry_service.dart';
import 'package:invoiceo/database/settings_file_guard.dart';
import 'package:invoiceo/models/company_info.dart';
import 'package:invoiceo/models/company_profile.dart';
import 'package:invoiceo/models/customer.dart';
import 'package:invoiceo/models/invoice.dart';
import 'package:invoiceo/models/invoice_item.dart';
import 'package:invoiceo/screens/dashboard_screen.dart';
import 'package:invoiceo/services/pdf/pdf_service.dart';
import 'package:invoiceo/services/pdf/pdf_settings.dart';
import 'package:invoiceo/utils/formatters.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/invoice_service.dart';
import 'package:invoiceo/database/product_service.dart';
import 'package:invoiceo/database/report_service.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/layouts/modern/modern_page_header.dart';
import 'package:invoiceo/layouts/modern/modern_shell.dart';
import 'package:invoiceo/models/product.dart';
import 'package:invoiceo/models/user.dart';
import 'package:invoiceo/providers/sqlite_repository_overrides.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_company_info_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_installation_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_invoice_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_payment_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_settings_repository.dart';
import 'package:invoiceo/screens/product_management_screen_v2.dart';
import 'package:invoiceo/services/backend_services.dart';


/// The text of a PDF drawn with Helvetica: every "(..)" string, joined.
String pdfText(List<int> bytes) {
  final raw = latin1.decode(bytes);
  final out = StringBuffer();
  for (final m in RegExp(r'stream\r?\n').allMatches(raw)) {
    final end = raw.indexOf('endstream', m.end);
    if (end < 0) continue;
    String content;
    try {
      content = latin1.decode(ZLibDecoder().convert(bytes.sublist(m.end, end)));
    } catch (_) {
      continue;
    }
    for (final t in RegExp(r'\(((?:\\.|[^\\)])*)\)').allMatches(content)) {
      out.write('${t.group(1)!.replaceAllMapped(RegExp(r'\\(.)'), (e) => e.group(1)!)} ');
    }
  }
  return out.toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late Directory dataDir;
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
    tmp = Directory.systemTemp.createTempSync('invoiceo_1018');
    dataDir = tmp;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => dataDir.path);
  });
  tearDownAll(() async {
    await DatabaseHelper().close();
    tmp.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  final admin = User(id: 'u', username: 'admin', password: '', userType: 'admin');

  /// Products: Rice (50), Dal (low, 5), Oil (out, 0), Soap (unlimited).
  /// Services: Repair (18%, SAC 9987), Delivery (0%, no SAC).
  Future<void> seed(WidgetTester tester) async {
    await tester.runAsync(() async {
      await DatabaseHelper().switchToFile('modern_products_${dbCounter++}.db');
      Product p(String id, String name, double price,
              {String type = 'product', double stock = 0, bool unlimited = false,
              int tax = 0, String hsn = '1006', double purchase = 0}) =>
          Product(id: id, name: name, description: '', price: price, stock: stock,
              hsncode: hsn, tax_rate: tax, type: type, unlimitedStock: unlimited,
              purchasePrice: purchase);
      await ProductService.insertProduct(p('p1', 'Rice', 60, stock: 50, purchase: 45));
      await ProductService.insertProduct(p('p2', 'Dal', 120, stock: 5));
      await ProductService.insertProduct(p('p3', 'Oil', 180, stock: 0));
      await ProductService.insertProduct(p('p4', 'Soap', 35, unlimited: true));
      await ProductService.insertProduct(
          p('s1', 'Repair', 500, type: 'service', tax: 18, hsn: '9987', unlimited: true));
      await ProductService.insertProduct(
          p('s2', 'Delivery', 40, type: 'service', hsn: '', unlimited: true));
      await ProductService.upsertProductMetadata(
          ProductMetadata(productId: 'p2', skuCode: 'DAL-500'));
    });
  }

  Future<void> pumpPage(WidgetTester tester,
      {String kind = 'product',
      bool modern = true,
      int initialTab = 0,
      Size size = const Size(1600, 1100),
      Locale? locale,
      bool inFrame = false,
      User? user}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final header = ValueNotifier<ModernPageHeader?>(null);
    addTearDown(header.dispose);
    final page = ProductManagementScreenV2(
        key: UniqueKey(),
        user: user ?? admin,
        modern: modern,
        kind: kind,
        initialTab: initialTab);
    final index = kind == 'service' ? 9 : 6;
    await tester.pumpWidget(ProviderScope(
      overrides: sqliteRepositoryOverrides,
      child: MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: !inFrame
              ? page
              : Column(children: [
                  ModernTopBar(
                    username: 'admin',
                    isAdmin: true,
                    onSearch: () {},
                    onCreate: (_) {},
                    onUserAction: (_) {},
                    page: index,
                    pageTitle: kind == 'service' ? 'Services' : 'Products',
                    header: header,
                  ),
                  Expanded(child: ModernHeaderScope(page: index, notifier: header, child: page)),
                ]),
        ),
      ),
    ));
    await settle(tester);
    await settle(tester);
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  TextFormField fieldWidget(WidgetTester tester, String label) =>
      tester.widget<TextFormField>(field(label));

  Future<Product> saved(WidgetTester tester, String name) async {
    final all = await tester.runAsync(ProductService.getAllProducts);
    return all!.singleWhere((p) => p.name == name);
  }

  Future<void> openNew(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('modernNewProduct')));
    await settle(tester);
    expect(find.byKey(const ValueKey('modernAddDialog')), findsOneWidget);
  }

  Future<void> fill(WidgetTester tester, String name,
      {String price = '40', String purchase = '30', String? stock, String? limit}) async {
    await tester.enterText(field('Name'), name);
    await tester.enterText(field('Sale Price'), price);
    await tester.enterText(field('Purchase Price'), purchase);
    if (stock != null) await tester.enterText(field('Stock'), stock);
    if (limit != null) await tester.enterText(field('Low-stock limit'), limit);
  }

  // ── 1. Tax percent ───────────────────────────────────────────────────────
  test('parseTaxRate and cleanTaxRate', () {
    expect(Product.parseTaxRate('18'), same(18));
    expect(Product.parseTaxRate('18.0'), isA<int>());
    expect(Product.parseTaxRate(' 2.5 '), 2.5);
    expect(Product.parseTaxRate('2,5'), 2.5);
    expect(Product.parseTaxRate('0.25'), 0.25);
    for (final bad in ['', 'abc', '-1', '100.5', '1,2,3', '.']) {
      expect(Product.parseTaxRate(bad), isNull, reason: bad);
    }
    expect(Product.cleanTaxRate(null), 0);
    expect(Product.cleanTaxRate(18.0), isA<int>());
    expect(AppFormatters.taxRateText(18.0), '18.0');
    expect(AppFormatters.taxRateText(0.07 * 100), '7.0');
    expect(AppFormatters.taxRateText(0.25), '0.25');
    expect(AppFormatters.taxRateLabel(28.000000000000004), '28');
    expect(AppFormatters.taxRateLabel(0.125), '0.125');
    expect(AppFormatters.taxRateLabel(0), '0');
    expect(AppFormatters.taxRateLabel(100), '100');
  });

  /// What a box holds after [s] is typed one key at a time.
  String typed(List<TextInputFormatter> formatters, String s) {
    var v = TextEditingValue.empty;
    for (final c in s.split('')) {
      var next = TextEditingValue(
          text: v.text + c,
          selection: TextSelection.collapsed(offset: v.text.length + 1));
      for (final f in formatters) {
        next = f.formatEditUpdate(v, next);
      }
      v = next;
    }
    return v.text;
  }

  test('tax and price boxes, key by key', () {
    String tax(String s) => typed([AppFormatters.taxRateInput], s);
    expect(tax('2.5'), '2.5');
    expect(tax('2,5'), '2,5');
    expect(tax('18%'), '18');
    expect(tax('1a8'), '18');
    expect(tax('2.5.5'), '2.55');
    String price(String s) =>
        typed([AppFormatters.priceInput, AppFormatters.amountInputCap], s);
    expect(price('1,500'), '1500', reason: 'used to become 500');
    expect(price('1,25,000.50'), '125000.50');
    expect(price('12.345'), '12.34', reason: 'used to empty the box');
    expect(price('99.99'), '99.99');
    expect(price('12345678901'), '1234567890');
    // Pasted in one go.
    final pasted = AppFormatters.priceInput.formatEditUpdate(
        TextEditingValue.empty,
        const TextEditingValue(
            text: 'Rs 1,500.00', selection: TextSelection.collapsed(offset: 11)));
    expect(pasted.text, isIn(['1500.00', '']));
    // A comma typed in the middle keeps the cursor where it was.
    final mid = AppFormatters.priceInput.formatEditUpdate(
        const TextEditingValue(
            text: '1500', selection: TextSelection.collapsed(offset: 1)),
        const TextEditingValue(
            text: '1,500', selection: TextSelection.collapsed(offset: 2)));
    expect(mid.text, '1500');
    expect(mid.selection.end, 1);
  });

  testWidgets('Add dialog: 2.5 and 2,5 are 2.5%, shown in the list; edit keeps it',
      (tester) async {
    await seed(tester);
    await pumpPage(tester, inFrame: true);
    for (final (name, tax) in [('Coin', '2.5'), ('Bar', '2,5')]) {
      await openNew(tester);
      await fill(tester, name, price: '1000', purchase: '900', stock: '5');
      await tester.enterText(field('Tax (%)'), tax);
      await tester.tap(find.text('Save Product'));
      await settle(tester);
      expect(find.byKey(const ValueKey('modernAddDialog')), findsNothing, reason: name);
      expect((await saved(tester, name)).tax_rate, 2.5, reason: name);
    }
    expect(find.text('2.5%'), findsWidgets);
    final coin = await saved(tester, 'Coin');
    await tester.tap(find.byKey(ValueKey('prodEdit_${coin.id}')));
    await settle(tester);
    expect(fieldWidget(tester, 'Tax Rate (%)').controller!.text, '2.5');
    await tester.enterText(field('Tax Rate (%)'), '0.25');
    await tester.tap(find.text('Save Changes'));
    await settle(tester);
    expect((await saved(tester, 'Coin')).tax_rate, 0.25);

    // A whole rate stays "18", never "18.0".
    await tester.tap(find.byKey(ValueKey('prodEdit_${coin.id}')));
    await settle(tester);
    await tester.enterText(field('Tax Rate (%)'), '18');
    await tester.tap(find.text('Save Changes'));
    await settle(tester);
    expect((await saved(tester, 'Coin')).tax_rate, isA<int>());
    expect(find.text('18%'), findsWidgets);
    // More than 100 is refused.
    await tester.tap(find.byKey(ValueKey('prodEdit_${coin.id}')));
    await settle(tester);
    await tester.enterText(field('Tax Rate (%)'), '101');
    await tester.tap(find.text('Save Changes'));
    await settle(tester);
    expect((await saved(tester, 'Coin')).tax_rate, 18);
    expect(tester.takeException(), isNull);
  });

  test('tax report: 2.5% and 0.125% of an item, and a bill at 0.25%', () async {
    await DatabaseHelper().switchToFile('modern_products_${dbCounter++}.db');
    Future<void> doc(String id, num itemTax, TaxMode mode, double billRate) =>
        InvoiceService.insertInvoice(Invoice(
          id: id, invoiceNumber: id, type: 'Invoice', date: DateTime(2026, 12, 20),
          customer: Customer(id: 'c', name: 'Ravi', email: '', phone: '', address: '', gstin: ''),
          items: [
            InvoiceItem(
                product: Product(id: 'x$id', name: 'Coin', description: '', price: 1000,
                    stock: 1, hsncode: '7118', tax_rate: itemTax),
                quantity: 1),
          ],
          taxRate: billRate, taxMode: mode,
        ));
    await doc('1', 2.5, TaxMode.perItem, 0);
    await doc('2', 0.125, TaxMode.perItem, 0);
    await doc('3', 0, TaxMode.global, 0.0025);
    final back = await InvoiceService.getInvoiceById('1');
    expect(back!.items.single.product.tax_rate, 2.5);
    expect(back.tax, closeTo(25, 1e-9));
    final buckets = await ReportService.getTaxByRate(
        DateTime(2026, 12, 1), DateTime(2026, 12, 31));
    expect({for (final b in buckets) b.rate: b.taxCollected},
        {0.125: closeTo(1.25, 1e-9), 0.25: closeTo(2.5, 1e-9), 2.5: closeTo(25, 1e-9)});
    final csv = ReportService.exportTaxCsv(buckets);
    for (final r in ['0.125', '0.25', '2.5']) {
      expect(csv, contains(r));
    }
  });

  // ── 2. Save Product ──────────────────────────────────────────────────────
  bool hasFocus(WidgetTester tester, String label) => tester
      .widget<EditableText>(
          find.descendant(of: field(label), matching: find.byType(EditableText)))
      .focusNode
      .hasFocus;

  testWidgets('Save with an empty Stock box: scrolls to it, cursor in it; second product starts at 0',
      (tester) async {
    await seed(tester);
    const size = Size(1280, 560);
    await pumpPage(tester, inFrame: true, size: size);
    await openNew(tester);
    await fill(tester, 'Pen', stock: '');
    await tester.pump();
    final before = tester.getRect(field('Stock'));
    await tester.tap(find.text('Save Product'));
    await settle(tester);
    expect(find.byKey(const ValueKey('modernAddDialog')), findsOneWidget);
    expect(hasFocus(tester, 'Stock'), isTrue);
    final after = tester.getRect(field('Stock'));
    final save = tester.getRect(find.text('Save Product'));
    expect(after.bottom, lessThanOrEqualTo(save.top),
        reason: 'visible above the buttons (was $before)');
    expect(after.top, greaterThan(0));

    // The first wrong box, when there are two.
    await tester.enterText(field('Sale Price'), '');
    await tester.tap(find.text('Save Product'));
    await settle(tester);
    expect(hasFocus(tester, 'Sale Price'), isTrue);

    await tester.enterText(field('Sale Price'), '40');
    await tester.enterText(field('Stock'), '3');
    await tester.tap(find.text('Save Product'));
    await settle(tester);
    expect((await saved(tester, 'Pen')).stock, 3);

    // The next product: the Stock box is 0 again, so it can be saved.
    await openNew(tester);
    expect(fieldWidget(tester, 'Stock').controller!.text, '0');
    await fill(tester, 'Pencil');
    await tester.tap(find.text('Save Product'));
    await settle(tester);
    expect((await saved(tester, 'Pencil')).stock, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Edit dialog with an empty Stock box puts the cursor in it', (tester) async {
    await seed(tester);
    await pumpPage(tester, inFrame: true);
    await tester.tap(find.byKey(const ValueKey('prodEdit_p2')));
    await settle(tester);
    await tester.enterText(field('Stock'), '');
    await tester.tap(find.text('Save Changes'));
    await settle(tester);
    expect(hasFocus(tester, 'Stock'), isTrue);
    expect((await saved(tester, 'Dal')).stock, 5);
  });

  // ── 3. Email and website ─────────────────────────────────────────────────
  Future<String> bill(InvoiceTemplate template, PageSize size,
      {String email = 'sales@sampleshop.example',
      String website = 'www.sampleshop.example',
      bool showEmail = true,
      bool showWebsite = true,
      Uint8List? logo,
      LogoPosition logoPosition = LogoPosition.left}) async {
    final f = pw.Font.helvetica(), b = pw.Font.helveticaBold();
    final settings = PdfGenerationSettings(
      company: CompanyInfo(
          name: 'SAMPLE SHOP', address: 'Road 1', phone: '99999', email: email,
          website: website, gstin: ''),
      template: template,
      invoicePrefix: 'INV-',
      showGst: true,
      showQuantity: true,
      showDiscount: true,
      showTypeTag: false,
      businessType: BusinessType.both,
      upiEntries: const [],
      showQrStr: 'false',
      showBankDetails: false,
      bankAccounts: const [],
      logoPosition: logoPosition,
      logoSizePx: 60,
      logoBytes: logo,
      signatureBytes: null,
      thankYouNote: '',
      datePattern: 'dd/MM/yyyy',
      showFooterBranding: true,
      themeColor: null,
      showPreviousBalance: false,
      pageFormat: PDFService.pageSizeToFormat(size),
      pageSize: size,
      showTotalQuantity: true,
      pdfTheme: pw.ThemeData.withFont(base: f, bold: b, italic: f, boldItalic: b),
      watermarkBytes: null,
      watermarkOpacity: 0.05,
      signaturePosition: 'right',
      descriptionNewLine: true,
      showCgstSgst: true,
      showDescription: false,
      landscape: false,
      fontSizeScale: 1,
      companyNameScale: 1,
      docTitleScale: 1,
      tableHeaderScale: 1,
      tableItemsScale: 1,
      totalsScale: 1,
      showEmail: showEmail,
      showWebsite: showWebsite,
    );
    final invoice = Invoice(
      id: 'i', invoiceNumber: '1', type: 'Invoice', date: DateTime(2026, 12, 26),
      customer: Customer(id: 'c', name: 'Ravi', email: '', phone: '', address: '', gstin: ''),
      items: [
        InvoiceItem(
            product: Product(id: 'x', name: 'Coin', description: '', price: 1000,
                stock: 1, hsncode: '7118', tax_rate: 2.5),
            quantity: 1),
      ],
      taxRate: 0, taxMode: TaxMode.perItem,
    );
    return pdfText(
        await PDFService.generateInvoicePDFWithSettings(invoice, settings).save());
  }

  final designs = {
    InvoiceTemplate.gridClassic: [PageSize.a4, PageSize.a5, PageSize.a6],
    InvoiceTemplate.compact: [PageSize.a6],
    InvoiceTemplate.classic: [PageSize.a4],
  };
  for (final MapEntry(key: template, value: sizes) in designs.entries) {
    for (final size in sizes) {
      test('${template.name} ${size.key}: email, website and 2.5% print', () async {
        final logo = await File('assets/images/demo_logo.png').readAsBytes();
        for (final l in [null, logo]) {
          for (final pos in [LogoPosition.left, LogoPosition.right]) {
            final text = await bill(template, size, logo: l, logoPosition: pos);
            expect(text, contains('Email: sales@sampleshop.example'));
            expect(text, contains('Web: www.sampleshop.example'));
            expect(text, contains('1.25%'), reason: 'half of 2.5% for CGST and SGST');
          }
          // Switched off in PDF settings, or empty: nothing is printed.
          final off = await bill(template, size,
              logo: l, showEmail: false, showWebsite: false);
          expect(off, isNot(contains('Email')));
          expect(off, isNot(contains('Web:')));
          if (template == InvoiceTemplate.classic) continue;
          final none = await bill(template, size, logo: l, email: '', website: '');
          expect(none, isNot(contains('Email')));
          expect(none, isNot(contains('Web:')));
        }
      });
    }
  }

  // ── 4. Damaged settings file ─────────────────────────────────────────────
  group('Settings file', () {
    late Directory dir;
    var n = 0;
    setUp(() => dir = Directory(p.join(tmp.path, 'data_${n++}'))..createSync());
    File file() => File(p.join(dir.path, SettingsFileGuard.fileName));
    File copy() => File(p.join(dir.path, SettingsFileGuard.copyName));
    List<String> damaged() => [
          for (final f in dir.listSync())
            if (p.basename(f.path).contains('damaged')) p.basename(f.path)
        ];

    test('no file yet: nothing happens', () {
      expect(SettingsFileGuard.check(dir), isFalse);
      expect(dir.listSync(), isEmpty);
    });

    test('a good file is left as it is and copied, without the sign-in', () {
      const text = '{"flutter.a":1,"flutter.session_user_id":"u1"}';
      file().writeAsStringSync(text);
      expect(SettingsFileGuard.check(dir), isFalse);
      expect(file().readAsStringSync(), text);
      expect(jsonDecode(copy().readAsStringSync()), {'flutter.a': 1});
      expect(damaged(), isEmpty);
    });

    final broken = <String, List<int>>{
      'empty': [],
      'zeros': List.filled(300, 0),
      'half written': utf8.encode('{"flutter.a":1,"flu'),
      'not text': [0xff, 0xfe, 0x80, 0x81],
      'not a map': utf8.encode('[1]'),
    };
    for (final MapEntry(key: name, value: bytes) in broken.entries) {
      test('$name: the copy takes its place, the damaged file is kept', () {
        file().writeAsStringSync('{"flutter.a":1}');
        SettingsFileGuard.check(dir);
        file().writeAsBytesSync(bytes);
        expect(SettingsFileGuard.check(dir), isTrue);
        expect(jsonDecode(file().readAsStringSync()), {'flutter.a': 1});
        expect(damaged(), hasLength(1));
        expect(File(p.join(dir.path, damaged().single)).readAsBytesSync(), bytes);
        expect(SettingsFileGuard.check(dir), isFalse, reason: 'fine at the next start');
      });

      test('$name, no copy: a new file that opens and says so once', () {
        file().writeAsBytesSync(bytes);
        expect(SettingsFileGuard.check(dir), isTrue);
        expect(jsonDecode(file().readAsStringSync()),
            {'flutter.settings_were_reset': true});
        expect(damaged(), hasLength(1));
      });
    }

    test('damaged file and damaged copy: still a new file', () {
      file().writeAsStringSync('{');
      copy().writeAsStringSync('{');
      expect(SettingsFileGuard.check(dir), isTrue);
      expect(jsonDecode(file().readAsStringSync()),
          {'flutter.settings_were_reset': true});
    });
  });

  group('Company list from the files', () {
    const id2 = '11111111-2222-4333-8444-555555555555';
    var n = 0;
    Future<void> company(String fileName, String name, DateTime changed) async {
      await DatabaseHelper().switchToFile(fileName);
      final d = await DatabaseHelper().database;
      await d.delete('company_info');
      await d.insert('company_info', CompanyInfo(name: name, address: '', phone: '',
          email: '', website: '', gstin: '').toMap()..remove('id'));
      await DatabaseHelper().close();
      final f = File(p.join(dataDir.path, fileName));
      expect(f.existsSync(), isTrue);
      f.setLastModifiedSync(changed);
    }

    setUp(() async {
      await DatabaseHelper().close();
      dataDir = Directory(p.join(tmp.path, 'companies_${n++}'))..createSync();
    });
    tearDown(() async {
      await DatabaseHelper().close();
      dataDir = tmp;
    });

    test('settings lost: both companies are back, the last used one is open', () async {
      await company('invoice_manager.db', 'First Shop', DateTime(2026, 12, 1));
      await company('invoice_manager_$id2.db', 'Second Shop', DateTime(2026, 12, 20));
      File(p.join(dataDir.path, 'invoice_manager_old.db')).writeAsStringSync('x');
      File(p.join(dataDir.path, 'invoice_manager.db.bak')).writeAsStringSync('x');
      SharedPreferences.setMockInitialValues({'settings_were_reset': true});
      await CompanyRegistryService.ensureDefaultCompanyRegistered(findCompanyFiles: true);
      expect(await CompanyRegistryService.getActiveCompanyId(), id2);
      expect(await CompanyRegistryService.getActiveCompanyDbFileName(),
          'invoice_manager_$id2.db');
      final prefs = await SharedPreferences.getInstance();
      final list = (jsonDecode(prefs.getString('company_registry')!) as List)
          .map((e) => CompanyProfile.fromJson(e as Map<String, dynamic>))
          .toList();
      expect(list.map((c) => (c.id, c.name)),
          [('default', 'First Shop'), (id2, 'Second Shop')]);
      expect(await SettingsFileGuard.takeResetNotice(), isTrue);
      expect(await SettingsFileGuard.takeResetNotice(), isFalse, reason: 'once');
    });

    test('settings from an older copy: a newer company is added, a deleted one is not kept', () async {
      await company('invoice_manager.db', 'First Shop', DateTime(2026, 12, 1));
      await company('invoice_manager_$id2.db', 'Second Shop', DateTime(2026, 12, 20));
      CompanyProfile c(String id, String file) => CompanyProfile(
          id: id, name: 'Kept name', dbFileName: file, createdAt: DateTime(2026));
      SharedPreferences.setMockInitialValues({
        'company_registry': jsonEncode([
          c('default', 'invoice_manager.db').toJson(),
          c('gone', 'invoice_manager_99999999-2222-4333-8444-555555555555.db').toJson(),
        ]),
        'active_company_id': 'default',
      });
      await CompanyRegistryService.ensureDefaultCompanyRegistered(findCompanyFiles: true);
      expect(await CompanyRegistryService.getActiveCompanyId(), 'default');
      final prefs = await SharedPreferences.getInstance();
      final list = (jsonDecode(prefs.getString('company_registry')!) as List)
          .map((e) => CompanyProfile.fromJson(e as Map<String, dynamic>));
      expect(list.map((c) => (c.id, c.name)),
          [('default', 'Kept name'), (id2, 'Second Shop')]);
    });

    test('a normal start changes nothing; a first start makes one company', () async {
      SharedPreferences.setMockInitialValues({});
      await CompanyRegistryService.ensureDefaultCompanyRegistered();
      final prefs = await SharedPreferences.getInstance();
      final first = prefs.getString('company_registry');
      expect((jsonDecode(first!) as List).single['id'], 'default');
      expect(await CompanyRegistryService.getActiveCompanyId(), 'default');
      await company('invoice_manager_$id2.db', 'Second Shop', DateTime(2026, 12, 20));
      await CompanyRegistryService.ensureDefaultCompanyRegistered();
      expect(prefs.getString('company_registry'), first);
    });

    test('a company file that cannot be read still gets a name', () async {
      File(p.join(dataDir.path, 'invoice_manager.db')).writeAsStringSync('not a database');
      SharedPreferences.setMockInitialValues({});
      await CompanyRegistryService.ensureDefaultCompanyRegistered(findCompanyFiles: true);
      final prefs = await SharedPreferences.getInstance();
      expect((jsonDecode(prefs.getString('company_registry')!) as List).single['name'],
          'My Company');
    });
  });

  testWidgets('the notice is shown once to the admin and opens Backup settings', (tester) async {
    await seed(tester);
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'settings_were_reset': true});
    await tester.runAsync(CompanyRegistryService.ensureDefaultCompanyRegistered);
    Future<void> open(User user) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(ProviderScope(
        overrides: sqliteRepositoryOverrides,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: DashboardScreen(user),
        ),
      ));
      await settle(tester);
    }

    await open(User(id: 'u2', username: 'staff', password: '', userType: 'user'));
    expect(find.text('Some settings were reset'), findsNothing, reason: 'kept for the admin');
    await open(admin);
    expect(find.text('Some settings were reset'), findsOneWidget);
    await tester.tap(find.text('Open Backup settings'));
    await settle(tester);
    expect(find.text('Some settings were reset'), findsNothing);
    final card = find.byKey(const ValueKey('autoBackupCard'));
    for (var i = 0; i < 6 && card.evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(card, findsOneWidget);
    await open(admin);
    expect(find.text('Some settings were reset'), findsNothing, reason: 'once');
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });
}
