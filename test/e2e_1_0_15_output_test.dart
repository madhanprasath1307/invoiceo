// Release QA (1.0.15): the OUTPUT side of the 1.0.15 fixes, through the
// app's real services:
//  * the plain-text ESC/POS thermal receipt
//    (ThermalPrinterService.buildReceiptBytesFor, settings read from the
//    database by PDFService.fetchPdfSettings),
//  * invoice PDFs (PDFService.generateInvoicePDF, settings set through
//    BackendServices.settings),
//  * backups (BackupManager create / restore).
//
// How PDF text is checked: the PDFs are the real ones (compressed, real TTF
// fonts). [_pdfText] inflates every stream of the saved file with zlib and
// decodes the text-showing strings in the content streams. The app's fonts
// are TrueType "unicode" fonts, which the pdf package writes as <hex> glyph
// codes: each 4-hex-digit code is an index into that font's own unicode map
// (PdfTtfFont.unicodeCMap.cmap, reachable through doc.document.fonts after
// save), selected by the "/Fn size Tf" operator before it. Literal (..)
// strings (Type1 fonts such as Helvetica) are decoded as-is. The pdf package
// draws word by word, so the result is a list of words / runs; tests look
// for whole runs (or substrings of the joined text).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:invoiceo/backup/backup_manager.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/company_registry_service.dart';
import 'package:invoiceo/database/customer_service.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/product_service.dart';
import 'package:invoiceo/models/company_info.dart';
import 'package:invoiceo/models/customer.dart';
import 'package:invoiceo/models/invoice.dart';
import 'package:invoiceo/models/invoice_item.dart';
import 'package:invoiceo/models/product.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_company_info_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_installation_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_invoice_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_payment_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_settings_repository.dart';
import 'package:invoiceo/services/backend_services.dart';
import 'package:invoiceo/services/pdf/pdf_service.dart';
import 'package:invoiceo/services/pdf/pdf_widgets.dart'
    show invoiceTaxLabel, roundNetTotal;
import 'package:invoiceo/services/thermal_printer_service_v1.dart';
import 'package:invoiceo/services/thermal_receipt_lines.dart';

const _companyPhone = '9876543210';

Product _p(String id, String name, double price,
        {int tax = 0, bool incl = false, String description = ''}) =>
    Product(
        id: id,
        name: name,
        description: description,
        price: price,
        stock: 999,
        hsncode: '1001',
        tax_rate: tax,
        priceIncludesTax: incl);

final _customer = Customer(
    id: 'c1',
    name: 'Madhan',
    email: '',
    phone: '9000000001',
    address: 'Chennai',
    gstin: '');

Invoice _inv(List<InvoiceItem> items,
        {TaxMode taxMode = TaxMode.none,
        double taxRate = 0,
        String id = 'i1'}) =>
    Invoice(
      id: id,
      invoiceNumber: '15',
      customer: _customer,
      items: items,
      date: DateTime(2026, 12, 4, 10, 30),
      type: 'Invoice',
      taxMode: taxMode,
      taxRate: taxRate,
      currencyCode: 'INR',
      currencySymbol: 'Rs.', // what the app stores for INR
    );

// ── PDF text ────────────────────────────────────────────────────────────────

/// Every text run drawn in [doc] (already saved to [bytes]). See the comment
/// at the top of the file.
List<String> _pdfText(pw.Document doc, Uint8List bytes) =>
    _pdfRuns(doc, bytes).map((r) => r.text).toList();

typedef _Run = ({String text, double x, double right, double y});

/// Like [_pdfText], with where each run starts on the page: the "x y Td"
/// the pdf package writes before every run, through the current
/// transformation ("a b c d e f cm", saved / restored by q / Q); [right] is
/// x plus the run's width from the font's own metrics.
List<_Run> _pdfRuns(pw.Document doc, Uint8List bytes) {
  final fonts = <String, PdfFont>{
    for (final f in doc.document.fonts) f.name: f,
  };
  final raw = latin1.decode(bytes);
  final runs = <_Run>[];
  const num = r'([-\d.]+)\s+';
  final token = RegExp(r'(/F\d+)\s+([-\d.]+)\s+Tf|<([0-9a-fA-F]+)>'
      r'|\(((?:\\.|[^\\)])*)\)|'
      '$num$num'
      r'Td'
      '|$num$num$num$num$num$num'
      r'cm|(?<![\w/])([qQ])(?!\w)');
  var from = 0;
  while (true) {
    final s = raw.indexOf('stream', from);
    if (s < 0) break;
    from = s + 6;
    if (s >= 3 && raw.substring(s - 3, s) == 'end') continue;
    var start = s + 6;
    if (raw.startsWith('\r\n', start)) {
      start += 2;
    } else if (raw.startsWith('\n', start)) {
      start += 1;
    } else {
      continue;
    }
    final end = raw.indexOf('endstream', start);
    if (end < 0) break;
    from = end + 9;
    final data = bytes.sublist(start, end);
    String content;
    try {
      content = latin1.decode(ZLibDecoder().convert(data));
    } catch (_) {
      content = latin1.decode(data);
    }
    if (!content.contains('Tf')) continue;
    PdfFont? font;
    var size = 0.0, x = 0.0, y = 0.0;
    // Current transformation [a b c d e f] and the q / Q stack.
    var ctm = <double>[1, 0, 0, 1, 0, 0];
    final saved = <List<double>>[];
    void add(String text) => runs.add((
          text: text,
          x: x,
          right:
              x + (font?.stringMetrics(text).advanceWidth ?? 0) * size * ctm[0],
          y: y,
        ));
    for (final m in token.allMatches(content)) {
      if (m.group(1) != null) {
        font = fonts[m.group(1)];
        size = double.parse(m.group(2)!);
      } else if (m.group(3) != null) {
        final hex = m.group(3)!;
        final f = font;
        if (f is PdfTtfFont && f.font.unicode) {
          final cmap = f.unicodeCMap.cmap;
          final sb = StringBuffer();
          for (var i = 0; i + 4 <= hex.length; i += 4) {
            final code = int.parse(hex.substring(i, i + 4), radix: 16);
            if (code < cmap.length) sb.writeCharCode(cmap[code]);
          }
          add(sb.toString());
        }
      } else if (m.group(4) != null) {
        add(m
            .group(4)!
            .replaceAllMapped(RegExp(r'\\([\\()])'), (e) => e.group(1)!));
      } else if (m.group(5) != null) {
        final tx = double.parse(m.group(5)!), ty = double.parse(m.group(6)!);
        x = ctm[0] * tx + ctm[2] * ty + ctm[4];
        y = ctm[1] * tx + ctm[3] * ty + ctm[5];
      } else if (m.group(7) != null) {
        final n = [for (var g = 7; g < 13; g++) double.parse(m.group(g)!)];
        ctm = [
          n[0] * ctm[0] + n[1] * ctm[2],
          n[0] * ctm[1] + n[1] * ctm[3],
          n[2] * ctm[0] + n[3] * ctm[2],
          n[2] * ctm[1] + n[3] * ctm[3],
          n[4] * ctm[0] + n[5] * ctm[2] + ctm[4],
          n[4] * ctm[1] + n[5] * ctm[3] + ctm[5],
        ];
      } else if (m.group(13) == 'q') {
        saved.add(ctm);
      } else if (m.group(13) == 'Q' && saved.isNotEmpty) {
        ctm = saved.removeLast();
      }
    }
  }
  return runs;
}

// ── Plain-text receipt ─────────────────────────────────────────────────────

/// The printed lines of a plain ESC/POS receipt (control codes stay at the
/// start of a line; the text itself is plain ASCII).
List<String> _receiptLines(List<int> bytes) =>
    String.fromCharCodes(bytes).split('\n');

/// The amount printed after "Rs." on the line that holds [label].
double _amountOn(List<String> lines, String label) {
  final line = lines.firstWhere((l) => l.contains(label),
      orElse: () => fail('no "$label" line in the receipt'));
  final m = RegExp(r'(-?)Rs\. (-?\d+\.\d\d)').firstMatch(line);
  if (m == null) fail('no amount on "$line"');
  final v = double.parse(m.group(2)!);
  return m.group(1) == '-' ? -v : v;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  var n = 0;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    BackendServices.configure(
      settings: SqliteSettingsRepository(),
      companyInfo: SqliteCompanyInfoRepository(),
      invoices: SqliteInvoiceRepository(),
      payments: SqlitePaymentRepository(),
      installation: SqliteInstallationRepository(),
    );
    tmp = Directory.systemTemp.createTempSync('invoiceo_e2e_1015');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => tmp.path);
    // Serve assets from the project folder so the real PdfFontService loads
    // every font (flutter_test's handler fails on parallel loads); package
    // assets (the ESC/POS capability profile) from the test asset bundle.
    final unitAssets =
        Platform.environment['UNIT_TEST_ASSETS'] ?? 'build/unit_test_assets';
    messenger.setMockMessageHandler('flutter/assets', (message) async {
      final key = Uri.decodeFull(utf8.decode(message!.buffer
          .asUint8List(message.offsetInBytes, message.lengthInBytes)));
      for (final file in [File(key), File('$unitAssets/$key')]) {
        if (file.existsSync()) {
          return ByteData.sublistView(file.readAsBytesSync());
        }
      }
      return null;
    });
  });
  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', null);
    await DatabaseHelper().close();
    tmp.deleteSync(recursive: true);
  });

  Future<void> freshDb() async {
    SharedPreferences.setMockInitialValues({});
    await DatabaseHelper().switchToFile('e2e_1015_${n++}.db');
    // A new database has a placeholder company; this one replaces it.
    await (await DatabaseHelper().database).delete('company_info');
    await BackendServices.companyInfo.insertCompanyInfo(CompanyInfo(
        name: 'Linga Nadar Stores',
        address: '12 Main Street, Chennai',
        phone: _companyPhone,
        email: '',
        website: '',
        gstin: '33ABCDE1234F1Z5',
        country: 'India'));
  }

  /// The plain-text receipt for [inv] on [size], with every setting read
  /// from the database the way the app does it.
  Future<List<String>> receipt(Invoice inv, PageSize size,
      {String layout = 'table', bool roundOff = false}) async {
    await BackendServices.settings.setPageSize(size);
    await BackendServices.settings.setInvoiceTemplate(InvoiceTemplate.thermal);
    await BackendServices.settings
        .setSetting(SettingKey.thermalItemLayout, layout);
    await BackendServices.settings
        .setSetting(SettingKey.showRoundOff, roundOff.toString());
    final s = await PDFService.fetchPdfSettings();
    expect(s.pageSize, size);
    expect(s.showRoundOff, roundOff);
    final bytes = await ThermalPrinterService.buildReceiptBytesFor(inv, s, 0);
    final text = String.fromCharCodes(bytes);
    expect(
        receiptNeedsImage(buildReceiptLines(inv, s,
            previousBalance: 0,
            dateFormatKey: 'dd/MM/yyyy',
            tableLayout: true)),
        isFalse,
        reason: 'plain ESC/POS text, not the picture receipt');
    expect(text, contains('TOTAL'));
    return _receiptLines(bytes);
  }

  Future<({pw.Document doc, Uint8List bytes, List<String> text})> invoicePdf(
      Invoice inv, InvoiceTemplate t, PageSize size) async {
    await BackendServices.settings.setPageSize(size);
    await BackendServices.settings.setInvoiceTemplate(t);
    final s = await PDFService.fetchPdfSettings();
    expect(s.template, t, reason: '${t.name} is used on ${size.name}');
    final doc = await PDFService.generateInvoicePDF(inv);
    final bytes = await doc.save();
    return (doc: doc, bytes: bytes, text: _pdfText(doc, bytes));
  }

  // ════════════════════════════════════════════════════════════════════════
  group('Thermal plain-text receipt: columns print in full', () {
    Invoice almirah(double price) => _inv([
          InvoiceItem(
              product: _p('a', 'Steel Almirah', price, tax: 18), quantity: 10)
        ], taxMode: TaxMode.perItem);

    for (final size in [PageSize.thermal58, PageSize.thermal80]) {
      test('${size.name}: rate 1250 x 10 prints 1250.00 and 12500.00',
          () async {
        await freshDb();
        final text = (await receipt(almirah(1250), size)).join('\n');
        expect(text, contains('1250.00'));
        expect(text, contains('12500.00'));
        expect(text, isNot(contains(' 250.00')), reason: 'leading digit cut');
        expect(text, isNot(contains(' 2500.00')), reason: 'leading digit cut');
      });

      test(
          '${size.name}: line numbers past 99 and quantity 12.25 print in full',
          () async {
        await freshDb();
        final inv = _inv([
          for (var i = 0; i < 101; i++)
            InvoiceItem(product: _p('i$i', 'Item $i', 10), quantity: 1),
          InvoiceItem(product: _p('r', 'Rice', 50), quantity: 12.25),
        ]);
        final lines = await receipt(inv, size);
        final text = lines.join('\n');
        expect(text, contains('100 Item'), reason: 'line 100');
        expect(text, contains('101 Item'), reason: 'line 101');
        expect(text, contains('102 Rice'), reason: 'line 102');
        if (size == PageSize.thermal80) {
          expect(text, contains('100 Item 99'));
          expect(text, contains('101 Item 100'));
          expect(text, isNot(contains('10 Item 99')));
        }
        final rice = lines.singleWhere((l) => l.contains('Rice'));
        expect(rice, contains('12.25'));
        expect(rice, contains('612.50'));
      });
    }

    test('thermal58: a huge rate falls back to the detailed layout', () async {
      await freshDb();
      final text =
          (await receipt(almirah(123456789), PageSize.thermal58)).join('\n');
      expect(text, contains('Rate:123456789.00'));
      expect(text, contains('1234567890.00'));
    });
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Thermal receipt: Subtotal and the before-tax Discount', () {
    for (final size in [PageSize.thermal58, PageSize.thermal80]) {
      test('${size.name}: Subtotal is printed without any discount', () async {
        await freshDb();
        final lines = await receipt(
            _inv([InvoiceItem(product: _p('s', 'Soap', 40), quantity: 2)]),
            size);
        expect(_amountOn(lines, 'Subtotal:'), 80.00);
        expect(lines.any((l) => l.contains('Discount:')), isFalse);
        expect(_amountOn(lines, 'TOTAL'), 80.00);
      });

      test('${size.name}: tax-inclusive discounted line adds up', () async {
        await freshDb();
        // 100 incl. 18% GST, Rs. 10 off: before tax 84.75 - 8.47.. = 76.27,
        // tax 13.73, total 90.00. The discount line shows the before-tax
        // 8.48 (from the printed 84.75 and 76.27), not the typed 10.
        final inv = _inv([
          InvoiceItem(
              product: _p('t', 'Toor Dal', 100, tax: 18, incl: true),
              quantity: 1,
              discount: 10),
        ], taxMode: TaxMode.perItem);
        final lines = await receipt(inv, size);
        expect(lines.any((l) => l.contains('-Rs. 8.48')), isTrue,
            reason: lines.where((l) => l.contains('Discount')).join('|'));
        final subtotal = _amountOn(lines, 'Subtotal:');
        final discount = _amountOn(lines, 'Discount:');
        final tax = _amountOn(lines, invoiceTaxLabel(inv));
        final total = _amountOn(lines, 'TOTAL');
        expect(subtotal, 84.75);
        expect(discount, -8.48);
        expect(tax, 13.73);
        expect(total, 90.00);
        expect(
            ((subtotal + discount + tax) * 100).round(), (total * 100).round(),
            reason: 'Subtotal - Discount + Tax = TOTAL, as printed');
      });
    }
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Round off', () {
    // Two lines at 50.002: total 100.004, printed as 100.00. The old round
    // off (rounded - net = -0.004) printed "-0.00".
    Invoice hundred() => _inv([
          for (final id in ['a', 'b'])
            InvoiceItem(product: _p(id, 'Item $id', 50.002), quantity: 1),
        ]);

    test('roundNetTotal: 100.00 gives 0.00 (never -0.00); 2.625 gives 0.37',
        () {
      final inv = hundred();
      expect(inv.total, isNot(100.0), reason: 'a total a hair over 100');
      expect(inv.total.toStringAsFixed(2), '100.00');
      expect(
          (inv.total.roundToDouble() - inv.total).toStringAsFixed(2), '-0.00',
          reason: 'what the old formula printed');
      final r = roundNetTotal(inv.total);
      expect(r.rounded, 100);
      expect(r.roundOff.toStringAsFixed(2), '0.00');
      for (final v in [100.00000000000001, 99.99999999999999, 100.0, 0.0]) {
        expect(roundNetTotal(v).roundOff.toStringAsFixed(2), '0.00',
            reason: '$v');
      }
      expect(2.625.toStringAsFixed(2), '2.63');
      final odd = roundNetTotal(2.625);
      expect(odd.rounded, 3);
      expect(odd.roundOff.toStringAsFixed(2), '0.37',
          reason: 'from the printed total 2.63, not 2.625');
    });

    for (final size in [PageSize.thermal58, PageSize.thermal80]) {
      test('${size.name}: receipt with the round-off setting on', () async {
        await freshDb();
        var lines = await receipt(hundred(), size, roundOff: true);
        var text = lines.join('\n');
        expect(text, contains('Round off:'));
        expect(_amountOn(lines, 'Round off:'), 0.0);
        expect(lines.singleWhere((l) => l.contains('Round off:')),
            contains('Rs. 0.00'));
        expect(text, isNot(contains('-0.00')));
        expect(_amountOn(lines, 'NET AMOUNT'), 100.00);

        final odd =
            _inv([InvoiceItem(product: _p('o', 'Odd', 2.625), quantity: 1)]);
        lines = await receipt(odd, size, roundOff: true);
        text = lines.join('\n');
        expect(_amountOn(lines, 'TOTAL'), 2.63);
        expect(_amountOn(lines, 'Round off:'), 0.37);
        expect(_amountOn(lines, 'NET AMOUNT'), 3.00);

        // Off: no round-off row.
        lines = await receipt(hundred(), size);
        expect(lines.any((l) => l.contains('Round off:')), isFalse);
      });
    }

    test('A4 classic PDF: Round off 0.00, never -0.00', () async {
      await freshDb();
      await BackendServices.settings
          .setSetting(SettingKey.showRoundOff, 'true');
      final pdf =
          await invoicePdf(hundred(), InvoiceTemplate.classic, PageSize.a4);
      final joined = pdf.text.join(' ');
      expect(joined, contains('Round off'));
      expect(joined, isNot(contains('-0.00')));
      expect(pdf.text, contains('100.00'));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Per-item CGST / SGST with one invoice-wide rate', () {
    Invoice globalIncl() => _inv([
          InvoiceItem(
              product: _p('a', 'Toor Dal', 118, tax: 5, incl: true),
              quantity: 3),
          InvoiceItem(
              product: _p('b', 'Ghee', 560, tax: 12, incl: true),
              quantity: 1,
              discount: 20),
          InvoiceItem(product: _p('c', 'Rice', 72.5), quantity: 2.5),
        ], taxMode: TaxMode.global, taxRate: 0.18);

    // Worked out by hand: 18% of each line's before-tax amount (the tax in
    // a tax-inclusive price backed out at the invoice rate, not the
    // product's own 5% / 12%).
    final expectedTax = [
      118 * 3 / 1.18 * 0.18, // 54.00
      (560 - 20) / 1.18 * 0.18, // 82.37
      72.5 * 2.5 * 0.18, // 32.625
    ];

    test('item tax shares add up to the invoice tax', () {
      final inv = globalIncl();
      expect(inv.tax, closeTo(expectedTax.reduce((a, b) => a + b), 1e-6));
      for (var i = 0; i < inv.items.length; i++) {
        expect(inv.itemTax(inv.items[i]), closeTo(expectedTax[i], 1e-6),
            reason: inv.items[i].product.name);
      }
      final sum = inv.items.fold<double>(0, (a, it) => a + inv.itemTax(it));
      expect(sum, closeTo(inv.tax, 1e-6));
    });

    test('A4 classic PDF with CGST/SGST columns builds and shows each share',
        () async {
      await freshDb();
      await BackendServices.settings
          .setSetting(SettingKey.showCgstSgst, 'true');
      final inv = globalIncl();
      final pdf = await invoicePdf(inv, InvoiceTemplate.classic, PageSize.a4);
      expect(pdf.bytes.length, greaterThan(2000));
      final joined = pdf.text.join(' ');
      expect(joined, contains('CGST'));
      expect(joined, contains('SGST'));
      for (var i = 0; i < inv.items.length; i++) {
        final half = (expectedTax[i] / 2).toStringAsFixed(2);
        expect(pdf.text.where((r) => r == half).length, greaterThanOrEqualTo(2),
            reason:
                '${inv.items[i].product.name}: CGST and SGST cells show $half');
      }
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Grid Classic', () {
    Invoice small() => _inv([
          InvoiceItem(product: _p('a', 'Cement ACC', 370), quantity: 2),
        ]);

    test('Show Phone off (no logo): the company phone is not printed',
        () async {
      await freshDb();
      expect(await BackendServices.settings.getCompanyLogo(),
          anyOf(isNull, isEmpty));
      // Control: on, the phone is there (so the text check really reads it).
      var pdf =
          await invoicePdf(small(), InvoiceTemplate.gridClassic, PageSize.a4);
      expect(pdf.text.join(' '), contains(_companyPhone));

      await BackendServices.settings.setShowPhone(false);
      pdf = await invoicePdf(small(), InvoiceTemplate.gridClassic, PageSize.a4);
      final joined = pdf.text.join(' ');
      expect(joined, contains('Linga'), reason: 'the header is still printed');
      expect(joined, isNot(contains(_companyPhone)));
    }, timeout: const Timeout(Duration(minutes: 3)));

    for (final position in ['left', 'right']) {
      test(
          'A6 with bank account, UPI QR and signature ($position) fits one page',
          () async {
        await freshDb();
        await BackendServices.settings.setBankAccounts(const [
          BankAccount(
              label: 'Current',
              bankName: 'HDFC Bank',
              accountNumber: '50200012345678',
              ifscCode: 'HDFC0001234',
              isDefault: true),
        ]);
        await BackendServices.settings.setShowBankDetails(true);
        await BackendServices.settings.setUpiIds(const [
          UpiEntry(label: 'Shop', id: 'lingastores@okhdfcbank', isDefault: true)
        ]);
        await BackendServices.settings.setSetting(SettingKey.showUpiQr, 'true');
        await BackendServices.settings.setSignatureImage(
            base64Encode(File('assets/images/sig.jpeg').readAsBytesSync()));
        await BackendServices.settings
            .setSetting(SettingKey.signaturePosition, position);
        final pdf =
            await invoicePdf(small(), InvoiceTemplate.gridClassic, PageSize.a6);
        final joined = pdf.text.join(' ');
        expect(joined, contains('Bank Account Details'));
        expect(joined, contains('Pay via UPI'));
        expect(joined, contains('Signature'));
        // Before the fix the A4-sized bank / UPI boxes pushed the row past
        // the page edge: the signature (right) or the UPI id (left) was cut
        // off. Every word must end on the paper.
        final width = PdfPageFormat.a6.width;
        final off = _pdfRuns(pdf.doc, pdf.bytes)
            .where((r) => r.x < 0 || r.right > width)
            .map((r) => '${r.text} (${r.x.round()}-${r.right.round()})')
            .toList();
        expect(off, isEmpty,
            reason: 'text past the ${width.round()}pt page edge');
        expect(pdf.doc.document.pdfPageList.pages.length, 1,
            reason: 'the signature row used to overflow onto a second page');
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Long item description', () {
    for (final t in [InvoiceTemplate.classic, InvoiceTemplate.gridClassic]) {
      test('${t.name} A4: a 5000-character description builds (printed: 1000)',
          () async {
        await freshDb();
        await BackendServices.settings
            .setSetting(SettingKey.showDescriptionInPdf, 'true');
        final item = InvoiceItem(
            product: _p('a', 'Cement ACC', 370),
            quantity: 2,
            description: 'lorem ' * 834); // 5004 characters
        expect(
            item.effectiveDescription.length, greaterThanOrEqualTo(5000 - 1));
        expect(item.printedDescription.length, 1000);
        final pdf = await invoicePdf(_inv([item]), t, PageSize.a4);
        expect(pdf.bytes.length, greaterThan(2000));
        final words = pdf.text
            .join(' ')
            .split(RegExp(r'\s+'))
            .where((w) => w.startsWith('lorem'))
            .length;
        expect(words, greaterThan(100), reason: 'the description is printed');
        expect(words, lessThanOrEqualTo(167),
            reason: 'only the first 1000 characters (166.7 words) print');
      }, timeout: const Timeout(Duration(minutes: 3)));
    }
  });

  // ════════════════════════════════════════════════════════════════════════
  group('Backup', () {
    Future<List<int>> counts() async {
      final db = await DatabaseHelper().database;
      return [
        (await db.query('customers')).length,
        (await db.query('products')).length,
      ];
    }

    Future<void> seedOne() async {
      await CustomerService.insertCustomer(_customer);
      await ProductService.insertProduct(_p('p1', 'Soap', 40));
    }

    Future<void> addMore() async {
      await CustomerService.insertCustomer(Customer(
          id: 'c2',
          name: 'Later',
          email: '',
          phone: '',
          address: '',
          gstin: ''));
    }

    Future<String> backupOf(BackupType type) async {
      final res = await BackupManager().createBackup(
          companyId: defaultCompanyId,
          companyName: 'Linga',
          customPath: '${tmp.path}/made_${n++}',
          type: type);
      expect(res.success, isTrue, reason: res.message);
      return res.filePath!;
    }

    Map<String, dynamic> readJson(String path) =>
        jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

    String writeJson(Map<String, dynamic> data, String name) {
      final f = File('${tmp.path}/${n++}_$name.json')
        ..writeAsStringSync(jsonEncode(data));
      return f.path;
    }

    test('a .invoicedb backup made by the app restores', () async {
      await freshDb();
      await seedOne();
      final path = await backupOf(BackupType.database);
      await addMore();
      expect(await counts(), [2, 1]);
      final res = await BackupManager().restoreBackup(backupPath: path);
      expect(res.success, isTrue, reason: res.message);
      expect(await counts(), [1, 1]);
    });

    test('a .invoicedb from a newer database version is refused, data kept',
        () async {
      await freshDb();
      await seedOne();
      final path = await backupOf(BackupType.database);
      final newer = '${tmp.path}/newer_${n++}.invoicedb';
      File(path).copySync(newer);
      final db = await databaseFactoryFfi.openDatabase(newer,
          options: OpenDatabaseOptions(singleInstance: false));
      await db
          .execute('PRAGMA user_version = ${DatabaseHelper().dbVersion + 1}');
      expect(await db.getVersion(), DatabaseHelper().dbVersion + 1);
      await db.close();
      await addMore();
      final res = await BackupManager().restoreBackup(backupPath: newer);
      expect(res.success, isFalse);
      expect(res.message, contains('made by a newer version of Invoiceo'));
      expect(await counts(), [2, 1], reason: 'nothing changed');
    });

    test('JSON from a newer database version is refused, data kept', () async {
      await freshDb();
      await seedOne();
      final data = readJson(await backupOf(BackupType.json));
      (data['_metadata'] as Map<String, dynamic>)['db_version'] =
          DatabaseHelper().dbVersion + 1;
      final path = writeJson(data, 'newer');
      await addMore();
      final res = await BackupManager().restoreBackup(backupPath: path);
      expect(res.success, isFalse);
      expect(res.message, contains('made by a newer version of Invoiceo'));
      expect(await counts(), [2, 1], reason: 'nothing changed');
    });

    test('JSON with a column this version does not have is refused, data kept',
        () async {
      await freshDb();
      await seedOne();
      final data = readJson(await backupOf(BackupType.json));
      final customers =
          (data['customers'] as List).cast<Map<String, dynamic>>();
      customers.first['loyalty_points'] = 12;
      final path = writeJson(data, 'unknown_column');
      await addMore();
      final res = await BackupManager().restoreBackup(backupPath: path);
      expect(res.success, isFalse);
      expect(res.message, contains('does not know'));
      expect(res.message, contains('customers.loyalty_points'));
      expect(await counts(), [2, 1], reason: 'nothing changed');
    });

    test('JSON with an android_metadata table (Android backup) restores',
        () async {
      await freshDb();
      await seedOne();
      final data = readJson(await backupOf(BackupType.json));
      data['android_metadata'] = [
        {'locale': 'en_US'}
      ];
      final path = writeJson(data, 'android');
      await addMore();
      final res = await BackupManager().restoreBackup(backupPath: path);
      expect(res.success, isTrue, reason: res.message);
      expect(await counts(), [1, 1]);
    });

    test('a JSON backup made by the app records the database version',
        () async {
      await freshDb();
      await seedOne();
      final data = readJson(await backupOf(BackupType.json));
      final meta = data['_metadata'] as Map<String, dynamic>;
      expect(meta['db_version'], DatabaseHelper().dbVersion);
      // And it restores as-is.
      final res = await BackupManager()
          .restoreBackup(backupPath: writeJson(data, 'as_made'));
      expect(res.success, isTrue, reason: res.message);
    });
  });
}
