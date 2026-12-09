// The pictures for the website's "Backup and data security" page, from the
// real Modern screens with the same sample shop as
// marketing_screenshots_test.dart (never your own data). Run:
//   flutter test tool/screenshots/backup_page_shots_test.dart
//   flutter test tool/screenshots/backup_page_shots_test.dart --dart-define=SHOT_LOCALE=ta
//   flutter test tool/screenshots/backup_page_shots_test.dart --dart-define=SHOT_LOCALE=hi
// Output (2160x1350, the size the website's window frame expects), clean
// pictures the page draws its own highlight boxes over:
// ../invoiceo-website/assets/images/screens/backup-auto.png, backup-saved.png,
// backup-restore.png, backup-warning.png, backup-restored.png (-ta / -hi with
// SHOT_LOCALE; another folder with --dart-define=SCREENS_OUT=/some/folder).
// Each run also writes tool/screenshots/backup_boxes_<en|ta|hi>.json: where
// those boxes go, [x, y, w, h] in a 1280x800 picture, about 6 px outside
// each control.
//
//  1. backup-auto: Settings > Backup, automatic backup on, every day, 10
//     copies, into a Google Drive folder, last backup 2 hours ago.
//  2. backup-saved: the Manual backup card and the saved backups list.
//  3. backup-restore: "Import / restore" -> the Restore Backup question
//     (Cancel is pressed; nothing is restored).
//  4. backup-warning: the dashboard's red "Automatic backup failed" banner.
//  5. backup-restored: a real restore of a real automatic backup (made by
//     the app's own code in the test's temp folder) -> "Restore Successful".
//     "Close App Now" (exit) is never pressed.
//
// --dart-define=SHOT_MARKERS=true draws green boxes with numbers (1, 2, 3...)
// on the pictures instead (same file names: give them their own SCREENS_OUT).
// --dart-define=SHOT_BOX_CHECK=true outlines every box of the .json on the
// pictures, named *-boxcheck.png, to check them (also with its own
// SCREENS_OUT).
//
// Nothing is written anywhere but the test's own temp folder, the pictures
// and the .json: "Back up now" is never pressed, the Drive folder (G:/...)
// does not exist on this computer, and the last backup is recent, so the
// dashboard's check never tries to make one.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show DateFormat, Intl;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:invoiceo/backup/auto_backup_service.dart';
import 'package:invoiceo/backup/backup_manager.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/database/company_info_service.dart';
import 'package:invoiceo/database/company_registry_service.dart';
import 'package:invoiceo/database/customer_service.dart';
import 'package:invoiceo/database/database_helper.dart';
import 'package:invoiceo/database/invoice_draft_service.dart';
import 'package:invoiceo/database/invoice_service.dart';
import 'package:invoiceo/database/payment_service.dart';
import 'package:invoiceo/database/product_service.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/layouts/ui_layout.dart';
import 'package:invoiceo/models/company_info.dart';
import 'package:invoiceo/models/customer.dart';
import 'package:invoiceo/models/invoice.dart';
import 'package:invoiceo/models/invoice_draft.dart';
import 'package:invoiceo/models/invoice_item.dart';
import 'package:invoiceo/models/product.dart';
import 'package:invoiceo/models/user.dart';
import 'package:invoiceo/providers/locale_provider.dart';
import 'package:invoiceo/providers/sqlite_repository_overrides.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_company_info_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_installation_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_invoice_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_payment_repository.dart';
import 'package:invoiceo/repositories/sqlite/sqlite_settings_repository.dart';
import 'package:invoiceo/screens/dashboard_screen.dart';
import 'package:invoiceo/screens/settings/backup_ui.dart';
import 'package:invoiceo/services/backend_services.dart';
import 'package:invoiceo/theme/app_theme.dart';

const _outDefault = '../invoiceo-website/assets/images/screens';
const _out = String.fromEnvironment('SCREENS_OUT', defaultValue: _outDefault);
const _locale = String.fromEnvironment('SHOT_LOCALE');
const _suffix = _locale == '' ? '' : '-$_locale';
const _lang = _locale == '' ? 'en' : _locale;
const _markers = bool.fromEnvironment('SHOT_MARKERS');
const _boxCheck = bool.fromEnvironment('SHOT_BOX_CHECK');
const _boxesFile = 'tool/screenshots/backup_boxes_$_lang.json';
// The website shows the pictures as 1280x800; boxes sit this far outside.
const _boxScale = 1280 / 1440; // logical 1440x900 -> 1280x800
const _boxPad = 6;
const _green = Color(0xFF00C853);
const _scriptFonts = ['NotoSansTamil', 'NotoSansDevanagari', 'ShotEmoji'];

// Forward slashes on purpose: on macOS package:path would show a Windows
// path (G:\...) whole as the folder's name. Still read as Google Drive.
const _driveFolder = 'G:/My Drive/Invoiceo Backups';
const _pickedFile =
    '$_driveFolder/invoiceo_auto_sri-murugan-traders-1a2b3c4d_20261209-093000.invoicedb';

Future<void> _loadFont(String family, List<String> files, {String? dir}) async {
  dir ??=
      '${Platform.environment['HOME']}/development/flutter/bin/cache/artifacts/material_fonts';
  final loader = FontLoader(family);
  for (final f in files) {
    final bytes = File('$dir/$f').readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
  }
  await loader.load();
}

/// The open-file dialog hands back [path] (a backup in the Drive folder);
/// the folder dialog is cancelled (never used here).
class _FakePicker extends FilePicker {
  String path = _pickedFile;
  int size = 1418240;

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
  }) async =>
      FilePickerResult([
        PlatformFile(path: path, name: p.basename(path), size: size),
      ]);

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async =>
      null;
}

/// Where a mark's number goes, from the green box.
typedef _Place = Offset Function(Rect box);
Offset _topLeft(Rect b) => b.topLeft + const Offset(-14, -14);
Offset _left(Rect b) => Offset(b.left - 28, b.center.dy);
Offset _right(Rect b) => Offset(b.right + 28, b.center.dy);

const _dot = 40.0; // the number's circle

/// A green box round [target] and a green circle with [number] near it.
Widget _mark(Rect target, int number, _Place place) {
  final box = target.inflate(5);
  final c = place(box);
  // Always inside the 1440 x 900 window.
  final cx = c.dx.clamp(_dot / 2 + 2, 1440 - _dot / 2 - 2).toDouble();
  final cy = c.dy.clamp(_dot / 2 + 2, 900 - _dot / 2 - 2).toDouble();
  return Stack(children: [
    Positioned.fromRect(
      rect: box,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: _green, width: 4),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    ),
    Positioned(
      left: cx - _dot / 2,
      top: cy - _dot / 2,
      width: _dot,
      height: _dot,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: _green,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2.5),
          boxShadow: const [
            BoxShadow(color: Color(0x40000000), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: Center(
          child: Text('$number',
              style: const TextStyle(
                  fontFamily: 'Roboto',
                  color: Colors.white,
                  fontSize: 21,
                  height: 1.0,
                  fontWeight: FontWeight.bold,
                  decoration: TextDecoration.none)),
        ),
      ),
    ),
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  final picker = _FakePicker();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    registerFallbackNumberSymbols();
    BackendServices.configure(
      settings: SqliteSettingsRepository(),
      companyInfo: SqliteCompanyInfoRepository(),
      invoices: SqliteInvoiceRepository(),
      payments: SqlitePaymentRepository(),
      installation: SqliteInstallationRepository(),
    );
    tmp = Directory.systemTemp.createTempSync('invoiceo_backup_shots');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => tmp.path);
    // No macOS bookmark plugin in a test; the Drive folder is never opened.
    AutoBackupFolderAccess.instance = const PlainFolderAccess();
    FilePicker.platform = picker;
    if (_locale != '') await initializeDateFormatting(_locale);
    await _loadFont('Roboto', [
      'Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf', 'Roboto-Black.ttf',
    ]);
    await _loadFont('MaterialIcons', ['MaterialIcons-Regular.otf']);
    await _loadFont('NotoSansTamil', ['NotoSansTamil-Regular.ttf', 'NotoSansTamil-Bold.ttf'],
        dir: 'assets/fonts');
    await _loadFont('NotoSansDevanagari',
        ['NotoSansDevanagari-Regular.ttf', 'NotoSansDevanagari-Bold.ttf'],
        dir: 'assets/fonts');
    // The greeting's wave; a test has no system fonts to fall back on.
    final emoji = File('/System/Library/Fonts/Apple Color Emoji.ttc');
    if (emoji.existsSync()) {
      final loader = FontLoader('ShotEmoji')
        ..addFont(Future.value(ByteData.view(emoji.readAsBytesSync().buffer)));
      await loader.load();
    }
    Directory(_out).createSync(recursive: true);
  });
  tearDownAll(() async {
    await DatabaseHelper().close();
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<void> settle(WidgetTester tester, [int rounds = 14]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> settleUntil(WidgetTester tester, bool Function() done, {int max = 150}) async {
    for (var i = 0; i < max && !done(); i++) {
      await settle(tester, 1);
    }
    await settle(tester, 4);
  }

  final marks = ValueNotifier<List<(Rect, int, _Place)>>(const []);
  // SHOT_BOX_CHECK: the boxes of the .json, in logical pixels, with names.
  final checks = ValueNotifier<List<(Rect, String)>>(const []);
  // picture -> box name -> [x, y, w, h] in 1280x800.
  final boxes = <String, Map<String, List<int>>>{};

  void writeBoxes() {
    final b = StringBuffer('{\n');
    final pictures = boxes.entries.toList();
    for (var i = 0; i < pictures.length; i++) {
      b.writeln('  ${jsonEncode(pictures[i].key)}: {');
      final rows = pictures[i].value.entries.toList();
      for (var j = 0; j < rows.length; j++) {
        b.writeln('    ${jsonEncode(rows[j].key)}: ${jsonEncode(rows[j].value)}'
            '${j < rows.length - 1 ? ',' : ''}');
      }
      b.writeln('  }${i < pictures.length - 1 ? ',' : ''}');
    }
    b.writeln('}');
    File(_boxesFile).writeAsStringSync(b.toString());
  }

  /// [r] (logical, 1440x900) as [x, y, w, h] in 1280x800, [_boxPad] outside.
  List<int> box1280(Rect r) {
    final l = (r.left * _boxScale - _boxPad).round().clamp(0, 1280);
    final t = (r.top * _boxScale - _boxPad).round().clamp(0, 800);
    final rt = (r.right * _boxScale + _boxPad).round().clamp(0, 1280);
    final bt = (r.bottom * _boxScale + _boxPad).round().clamp(0, 800);
    return [l, t, rt - l, bt - t];
  }

  // A text whose style names no font at all (e.g. the banner's "Open Backup
  // settings" button sets its own TextStyle) uses the system font in the
  // app, but the test's box font here. Give those the fonts the rest of the
  // picture uses (only on screen, until that text is next rebuilt).
  void realFonts() {
    for (final e in find.byType(RichText).evaluate()) {
      final ro = e.renderObject;
      if (ro is! RenderParagraph) continue;
      final span = ro.text;
      if (span is! TextSpan) continue;
      final style = span.style;
      if (style == null ||
          style.fontFamily != null ||
          (style.fontFamilyFallback?.isNotEmpty ?? false)) {
        continue;
      }
      ro.text = TextSpan(
        text: span.text,
        children: span.children,
        style: style.copyWith(fontFamily: 'Roboto', fontFamilyFallback: _scriptFonts),
        recognizer: span.recognizer,
        mouseCursor: span.mouseCursor,
        semanticsLabel: span.semanticsLabel,
        locale: span.locale,
        spellOut: span.spellOut,
      );
    }
  }

  /// Saves the picture and the places of its [boxRects] (name -> where, read
  /// once the picture is ready). With SHOT_MARKERS, green marks on
  /// [targets] (number, where the number goes).
  Future<void> shot(WidgetTester tester, String name,
      Map<String, Rect Function()> boxRects,
      [List<(Finder, int, _Place)> targets = const []]) async {
    // Only the backup pictures are ever written.
    assert(name.startsWith('backup-'));
    await settle(tester);
    realFonts();
    await tester.pump();
    boxes[name] = {for (final e in boxRects.entries) e.key: box1280(e.value())};
    writeBoxes();
    if (_markers) {
      marks.value = [
        for (final (f, n, place) in targets)
          (() {
            expect(f, findsOneWidget, reason: '$f');
            return (tester.getRect(f), n, place);
          })(),
      ];
    }
    if (_boxCheck) {
      checks.value = [
        for (final MapEntry(key: k, value: v) in boxes[name]!.entries)
          (Rect.fromLTWH(v[0] / _boxScale, v[1] / _boxScale, v[2] / _boxScale,
              v[3] / _boxScale), k),
      ];
    }
    await tester.pump();
    final file = '$name$_suffix${_boxCheck ? '-boxcheck' : ''}.png';
    final boundary =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shotRoot')));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$_out/$file').writeAsBytesSync(data!.buffer.asUint8List());
    });
    // ignore: avoid_print
    print('saved $_out/$file');
    marks.value = const [];
    checks.value = const [];
    await tester.pump();
  }

  // The sample shop of marketing_screenshots_test.dart.
  Future<void> seed() async {
    await DatabaseHelper().switchToFile('invoice_manager.db');
    // A new database already has a placeholder row: fill that one in.
    final existing = await CompanyInfoService.getCompanyInfo();
    final save = existing == null
        ? CompanyInfoService.insertCompanyInfo
        : CompanyInfoService.updateCompanyInfo;
    await save(CompanyInfo(
        id: existing?.id,
        name: 'Sri Murugan Traders', address: '12, Big Bazaar Street, Madurai 625001',
        phone: '12345 00010', email: 'billing@srimurugan.example', website: 'www.srimurugan.example',
        gstin: '33ABCDE1234F1Z5', panNumber: 'ABCDE1234F'));
    await BackendServices.settings.setSetting(SettingKey.uiLayout, UiLayout.modern.name);
    await CompanyRegistryService.ensureDefaultCompanyRegistered();

    final customers = [
      Customer(id: 'c1', name: 'Kannan', businessName: 'Kannan Stores', phone: '12345 00011',
          email: 'kannan@stores.example', address: '4, East Masi Street, Madurai', gstin: '33AAKCK1122L1Z9'),
      Customer(id: 'c2', name: 'Meena', businessName: 'Meena Textiles', phone: '12345 00012',
          email: '', address: 'Town Hall Road, Madurai', gstin: '33AAMCM3344N1Z2'),
      Customer(id: 'c3', name: 'Ravi Kumar', phone: '12345 00013', email: 'ravi@mail.example',
          address: 'Anna Nagar, Madurai', gstin: ''),
      Customer(id: 'c4', name: 'Anbu', businessName: 'Anbu Bakery', phone: '12345 00014',
          email: '', address: 'KK Nagar, Madurai', gstin: '33AAACA5566P1Z4'),
      Customer(id: 'c5', name: 'Lakshmi', phone: '12345 00015', email: '', address: '', gstin: ''),
      Customer(id: 'c6', name: 'Selvam', businessName: 'Selvam Hardware', phone: '12345 00016',
          email: '', address: 'Simmakkal, Madurai', gstin: ''),
      Customer(id: 'c7', name: 'Priya', phone: '12345 00017', email: 'priya@mail.example',
          address: 'Tallakulam, Madurai', gstin: ''),
    ];
    for (final c in customers) {
      await CustomerService.insertCustomer(c);
    }

    Product p(String id, String name, double price, double stock,
            {String hsn = '0902', int tax = 5, double cost = 0, String type = 'product',
            bool unlimited = false, String unit = 'pcs'}) =>
        Product(id: id, name: name, description: '', price: price, stock: stock, hsncode: hsn,
            tax_rate: tax, purchasePrice: cost, type: type, unlimitedStock: unlimited, unit: unit);
    final products = [
      p('p1', 'Wireless Mouse', 599, 42, hsn: '8471', cost: 440, tax: 18),
      p('p2', 'USB-C Cable 1m', 299, 6, hsn: '8544', cost: 190, tax: 18),
      p('p3', 'HDMI Cable 2m', 349, 35, hsn: '8544', cost: 240, tax: 18),
      p('p4', 'Dell 24" Monitor', 9499, 18, hsn: '8528', cost: 8300, tax: 18),
      p('p5', 'HD Webcam', 2499, 0, hsn: '8525', cost: 1900, tax: 18),
      p('p6', 'Mechanical Keyboard', 1899, 9, hsn: '8471', cost: 1450, tax: 18),
      p('p7', 'Laptop Stand', 899, 54, hsn: '9403', cost: 640, tax: 18),
      p('p8', 'Printer Paper A4 (500)', 349, 80, hsn: '4802', cost: 290, tax: 12),
      p('s1', 'Setup & Installation', 500, 0, hsn: '9987', tax: 18, type: 'service', unlimited: true),
      p('s2', 'Extended Warranty (1 yr)', 799, 0, hsn: '9987', tax: 18, type: 'service', unlimited: true),
    ];
    for (final x in products) {
      await ProductService.insertProduct(x);
    }
    await ProductService.upsertProductMetadata(
        ProductMetadata(productId: 'p1', skuCode: 'MSE-001'));

    final now = DateTime.now();
    Future<Invoice> invoice(Customer c, List<(int, double)> lines, int daysAgo,
        {double paid = 0, int? dueDays, String type = 'Invoice'}) async {
      final id = await InvoiceService.generateNextId();
      final number = await InvoiceService.generateNextInvoiceNumber(type);
      final inv = Invoice(
        id: id, invoiceNumber: number, customer: c, type: type,
        items: [for (final (i, q) in lines) InvoiceItem(product: products[i], quantity: q)],
        date: now.subtract(Duration(days: daysAgo)),
        dueDate: dueDays == null ? null : now.subtract(Duration(days: daysAgo - dueDays)),
        taxMode: TaxMode.perItem, currencyCode: 'INR', currencySymbol: 'Rs.',
      );
      await InvoiceService.insertInvoice(inv);
      final saved = (await InvoiceService.getInvoiceById(id))!;
      if (paid > 0) {
        await PaymentService.addPayment(
            invoice: saved, amountPaid: paid, datePaid: saved.date.add(const Duration(days: 2)));
      }
      return saved;
    }

    Future<void> paidInFull(Customer c, List<(int, double)> lines, int daysAgo) async {
      final inv = await invoice(c, lines, daysAgo);
      await PaymentService.addPayment(invoice: inv, amountPaid: inv.total, datePaid: inv.date);
    }

    final k = customers;
    await paidInFull(k[0], [(3, 1), (6, 5), (7, 10)], 150);
    await paidInFull(k[1], [(3, 1), (0, 4)], 115);
    await paidInFull(k[3], [(5, 3), (7, 10)], 105);
    await paidInFull(k[0], [(3, 2), (6, 3)], 90);
    await paidInFull(k[5], [(0, 6), (1, 10), (2, 6)], 75);
    await paidInFull(k[1], [(3, 2), (5, 4), (0, 4)], 60);
    await paidInFull(k[3], [(6, 10), (7, 10)], 50);
    await paidInFull(k[6], [(4, 6), (0, 2)], 42);
    await paidInFull(k[0], [(3, 3), (6, 5)], 35);
    await invoice(k[1], [(3, 4), (5, 2)], 28, paid: 3000, dueDays: 15);
    await invoice(k[3], [(0, 12), (2, 10), (9, 1)], 28, dueDays: 10);
    await paidInFull(k[2], [(0, 10), (1, 12), (6, 5)], 20);
    await paidInFull(k[5], [(4, 6), (7, 12)], 12);
    await paidInFull(k[0], [(3, 4), (0, 6), (6, 8)], 7);
    await invoice(k[0], [(3, 2), (6, 8), (0, 6)], 6, paid: 2000, dueDays: 21);
    await paidInFull(k[4], [(7, 5), (0, 2)], 5);
    await paidInFull(k[1], [(3, 3), (5, 2)], 4);
    await paidInFull(k[6], [(5, 4), (8, 1)], 3);
    await invoice(k[2], [(5, 3), (1, 6)], 2, dueDays: 15);
    await paidInFull(k[5], [(6, 4), (7, 6)], 1);
    await invoice(k[3], [(0, 20), (3, 1)], 0, dueDays: 30);
    await invoice(k[1], [(3, 5), (5, 4)], 3, type: 'Quotation');
    await invoice(k[6], [(0, 6), (9, 2)], 1, type: 'Quotation');

    // Stock as a real shop would have it now: two low, one out.
    final db = await DatabaseHelper().database;
    for (final (id, stock) in [
      ('p1', 42), ('p2', 6), ('p3', 35), ('p4', 18),
      ('p5', 0), ('p6', 9), ('p7', 54), ('p8', 80),
    ]) {
      await db.update('products', {'stock': stock}, where: 'id = ?', whereArgs: [id]);
    }

    await InvoiceDraftService.saveDraft(InvoiceDraft(
      id: 'draft-1',
      updatedAt: now,
      invoice: Invoice(
        id: '', customer: customers[0], type: 'Invoice', date: now,
        items: [
          InvoiceItem(product: products[0], quantity: 10),
          InvoiceItem(product: products[3], quantity: 2),
          InvoiceItem(product: products[6], quantity: 5),
          InvoiceItem(product: products[1], quantity: 12),
        ],
        taxMode: TaxMode.perItem, currencyCode: 'INR', currencySymbol: 'Rs.',
      ),
    ));
  }

  /// Backup files in the app's own backup folder (<tmp>/backups/default),
  /// named as the app names them, so the list reads: Manual backup (today),
  /// Before restore (yesterday), JSON export (3 days ago), Manual backup
  /// (a week ago), then older weekly manual backups (2, 3 and 4 weeks ago:
  /// with only four rows the page is too short to scroll the Manual backup
  /// card to the top). Returns the first (newest) and the "Before restore"
  /// file names.
  Future<(String, String)> seedBackupFiles(DateTime now) async {
    final dir = Directory(p.join(tmp.path, 'backups', defaultCompanyId))
      ..createSync(recursive: true);
    String iso(DateTime t) => t.toIso8601String().replaceAll(':', '-');
    DateTime day(int ago, int h, int m, int s, int ms) =>
        DateTime(now.year, now.month, now.day - ago, h, m, s, ms);
    var today = now.subtract(const Duration(minutes: 50));
    if (today.day != now.day) today = day(0, 0, 10, 0, 0);
    today = DateTime(today.year, today.month, today.day, today.hour, today.minute, 27, 482);
    const shop = 'Sri_Murugan_Traders';
    final first = 'invoice_backup_${shop}_${iso(today)}.invoicedb';
    final preRestore = 'invoice_backup_${shop}_pre_restore_${iso(day(1, 17, 42, 8, 913))}.invoicedb';
    final files = {
      first: 1418240, // 1.4 MB
      preRestore: 1372160, // 1.3 MB
      'invoice_backup_${shop}_${iso(day(3, 16, 40, 10, 120))}.json': 1782579, // 1.7 MB
      'invoice_backup_${shop}_${iso(day(7, 18, 5, 33, 271))}.invoicedb': 1302528, // 1.2 MB
      'invoice_backup_${shop}_${iso(day(14, 17, 52, 4, 806))}.invoicedb': 1279918, // 1.2 MB
      'invoice_backup_${shop}_${iso(day(21, 18, 20, 41, 37))}.invoicedb': 1243136, // 1.2 MB
      'invoice_backup_${shop}_${iso(day(28, 17, 48, 15, 559))}.invoicedb': 1218560, // 1.2 MB
    };
    files.forEach((name, bytes) =>
        File(p.join(dir.path, name)).writeAsBytesSync(List.filled(bytes, 1)));
    return (first, preRestore);
  }

  testWidgets('Backup page pictures', (tester) async {
    debugDisableShadows = false; // real shadows, not the test's black outline
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.runAsync(seed);

    // Automatic backup on, every day, 10 copies, into Google Drive; the
    // last one 2 hours ago (today), so the dashboard finds none due and never
    // tries to write to G:.
    final now = DateTime.now();
    var last = now.subtract(const Duration(hours: 2));
    final earlyToday = DateTime(now.year, now.month, now.day, 0, 5);
    if (last.isBefore(earlyToday)) last = earlyToday;
    final (firstRow, preRestore) = (await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AutoBackupSettings.enabledKey, true);
      await prefs.setString(AutoBackupSettings.frequencyKey, AutoBackupFrequency.daily.name);
      await prefs.setString(AutoBackupSettings.folderKey, _driveFolder);
      await prefs.setInt(AutoBackupSettings.keepKey, 10);
      await AutoBackupRecord.saveSuccess(defaultCompanyId, last, _driveFolder);
      return seedBackupFiles(now);
    }))!;

    final container = ProviderContainer(overrides: sqliteRepositoryOverrides);
    addTearDown(container.dispose);
    if (_locale != '') {
      // As applyAppLocale() does: the app's language, and dates and numbers in it.
      container.read(localeProvider.notifier).state = Locale(_locale);
      Intl.defaultLocale = _locale;
    }
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: const ValueKey('shotRoot'),
        child: Stack(textDirection: TextDirection.ltr, children: [
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light.copyWith(
                textTheme: AppTheme.light.textTheme.apply(
                    fontFamilyFallback: _scriptFonts)),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: _locale == '' ? null : Locale(_locale),
            home: DashboardScreen(
                User(id: 'u1', username: 'Madhan', password: 'x', userType: 'admin')),
          ),
          // The green boxes and numbers, above everything (dialogs too).
          ValueListenableBuilder<List<(Rect, int, _Place)>>(
            valueListenable: marks,
            builder: (_, list, __) => Directionality(
              textDirection: TextDirection.ltr,
              child: IgnorePointer(
                child: Stack(children: [
                  for (final (rect, n, place) in list) _mark(rect, n, place),
                ]),
              ),
            ),
          ),
          // SHOT_BOX_CHECK: every box of the .json, outlined and named.
          ValueListenableBuilder<List<(Rect, String)>>(
            valueListenable: checks,
            builder: (_, list, __) => Directionality(
              textDirection: TextDirection.ltr,
              child: IgnorePointer(
                child: Stack(children: [
                  for (final (rect, name) in list) ...[
                    Positioned.fromRect(
                      rect: rect,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              border: Border.all(color: const Color(0xFFE91E63), width: 2))),
                    ),
                    Positioned(
                      left: rect.left,
                      top: rect.top - 14,
                      child: ColoredBox(
                        color: const Color(0xFFE91E63),
                        child: Text(' $name ',
                            style: const TextStyle(
                                fontFamily: 'Roboto',
                                fontSize: 10,
                                color: Colors.white,
                                decoration: TextDecoration.none)),
                      ),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        ]),
      ),
    ));
    await settle(tester, 30);

    // The sidebar keys carry the label in the app's language.
    final l10n = lookupAppLocalizations(Locale(_locale == '' ? 'en' : _locale));
    Future<void> open(String nav) async {
      await tester.tap(find.byKey(ValueKey('modernNav_$nav')));
      await settle(tester, 20);
    }

    Finder key(String k) => find.byKey(ValueKey(k));
    Rect Function() at(Finder f) => () {
          expect(f, findsOneWidget, reason: '$f');
          return tester.getRect(f);
        };
    // The "Backup" tile (icon and label) in the Settings side list.
    final backupNav = at(find
        .ancestor(
            of: find.descendant(
                of: find.byType(NavigationRail),
                matching: find.text(l10n.settingsNavBackupLabel)),
            matching: find.byWidgetPredicate((w) => w is InkResponse))
        .first);
    // A dialog's own surface (the AlertDialog itself fills the window).
    final dialog = at(find
        .descendant(of: find.byType(AlertDialog), matching: find.byType(Material))
        .first);

    Future<void> openBackupSettings() async {
      await open(l10n.navSettings);
      await tester.tap(find
          .descendant(of: find.byType(NavigationRail), matching: find.text(l10n.settingsNavBackupLabel))
          .first);
      await settleUntil(
          tester,
          () =>
              key('autoBackupOptions').evaluate().isNotEmpty &&
              key('backupSavedTitle').evaluate().isNotEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty);
      await tester.pump(const Duration(milliseconds: 400)); // the options open with an animation
      await settle(tester);
    }

    // The Manual backup card at the top, with the gap the page leaves
    // between its cards above it.
    Future<void> scrollToManual() async {
      final manual = key('backupManualCard');
      await Scrollable.ensureVisible(tester.element(manual), alignment: 0);
      await tester.pump();
      final position = Scrollable.of(tester.element(manual)).position;
      position.jumpTo(position.pixels - 16);
      await settle(tester);
    }

    // ── 1. Settings > Backup: automatic backup ─────────────────────────────
    await openBackupSettings();
    expect(tester.widget<Switch>(key('autoBackupSwitch')).value, isTrue);
    expect(find.text('Google Drive'), findsOneWidget);
    expect(find.text(l10n.autoBackupLastBackup(l10n.backupTimeToday(DateFormat('HH:mm').format(last)))),
        findsOneWidget);
    final card = tester.getRect(key('autoBackupCard'));
    expect(card.top >= 0 && card.bottom <= 900, isTrue, reason: 'the whole card shows: $card');
    await shot(tester, 'backup-auto', {
      'switch': at(key('autoBackupSwitch')),
      'frequency': at(key('autoBackupFrequency')),
      'copies': at(key('autoBackupKeep')),
      'folder': at(key('autoBackupFolderTile')),
      'change_folder': at(key('autoBackupChooseFolder')),
      'badge': at(key('autoBackupCloudBadge')),
      'back_up_now': at(key('autoBackupNow')),
      // The line with its tick.
      'last_backup': () => at(key('autoBackupStatus'))().expandToInclude(at(find.descendant(
          of: key('autoBackupCard'), matching: find.byIcon(Icons.check_circle)))()),
      'auto_card': at(key('autoBackupCard')),
      'backup_nav': backupNav,
    }, [
      (key('autoBackupSwitch'), 1, _topLeft),
      (key('autoBackupFrequency'), 2, _topLeft),
      (key('autoBackupChooseFolder'), 3, _topLeft),
      (key('autoBackupCloudBadge'), 4, _right),
    ]);

    // ── 2. Manual backup and the saved backups ─────────────────────────────
    await scrollToManual();
    expect(find.text(l10n.backupSavedTitle(7)), findsOneWidget);
    expect(find.text(l10n.backupKindBeforeRestore), findsOneWidget);
    await shot(tester, 'backup-saved', {
      'create_backup': at(key('backupCreateButton')),
      'export_json': at(key('backupExportJsonButton')),
      'import_restore': at(key('backupImportButton')),
      'saved_title': at(find.ancestor(
          of: key('backupSavedTitle'), matching: find.byType(BackupSectionHeader))),
      'first_row': at(key('backupRow_$firstRow')),
      'first_row_menu': at(find.descendant(
          of: key('backupRow_$firstRow'), matching: find.byType(PopupMenuButton<String>))),
      'before_restore_row': at(key('backupRow_$preRestore')),
      'backup_nav': backupNav,
    }, [
      (key('backupCreateButton'), 1, _left),
      (key('backupImportButton'), 2, _right),
      (key('backupRow_$preRestore'), 3, _left),
    ]);

    // ── 3. Import / restore -> "Restore Backup?" (then Cancel) ─────────────
    // The fake open-file dialog returns a backup in the Drive folder; the
    // app asks before replacing anything, so no file is read.
    await tester.tap(key('backupImportButton'));
    await settleUntil(tester, () => find.text(l10n.backupRestoreConfirmBody).evaluate().isNotEmpty);
    expect(find.text(l10n.backupRestoreConfirmTitle), findsOneWidget);
    final confirm = find.widgetWithText(TextButton, l10n.actionConfirm);
    final cancel = find.widgetWithText(TextButton, l10n.actionCancel);
    await shot(tester, 'backup-restore', {
      'dialog': dialog,
      'confirm': at(confirm),
      'cancel': at(cancel),
    }, [
      (confirm, 1, _right),
    ]);
    await tester.tap(cancel);
    await settle(tester, 20);
    expect(find.text(l10n.backupRestoreConfirmBody), findsNothing);

    // ── 4. The dashboard warning ───────────────────────────────────────────
    // The last automatic backup could not find the Drive folder (Google
    // Drive was not running). The last good one is still recent, so no new
    // attempt is made.
    await tester.runAsync(() async {
      await AutoBackupRecord.saveError(
          defaultCompanyId,
          AutoBackupError(AutoBackupErrorCode.folderMissing, _driveFolder,
              DateTime.now().subtract(const Duration(minutes: 20))));
      await AutoBackupService().refreshStatus();
    });
    await open(l10n.navDashboard);
    // Last month, as on the website's dashboard picture.
    for (final k in ['modernDashRange', 'modernDashTrendRange']) {
      await tester.tap(key(k));
      await settle(tester, 10);
      await tester.tap(key('modernPreset_lastMonth').last);
      await settle(tester, 30);
    }
    expect(key('autoBackupWarningBanner'), findsOneWidget);
    expect(find.text(l10n.autoBackupBannerMessage(l10n.autoBackupReasonFolderMissing)),
        findsOneWidget);
    await shot(tester, 'backup-warning', {
      // The red box itself (the banner's own space below it left out).
      'banner': at(find
          .descendant(of: key('autoBackupWarningBanner'), matching: find.byType(DecoratedBox))
          .first),
      'open_settings': at(key('autoBackupWarningOpen')),
    }, [
      (key('autoBackupWarningOpen'), 1, _left),
    ]);

    // ── 5. A real restore -> "Restore Successful" ──────────────────────────
    // The automatic backup works again (as in picture 1), and its copy in
    // the "Drive" folder is a real one, made by the app's own code inside
    // the test's temp folder. Restoring it replaces the temp database with
    // the same shop's data.
    final restorePath = (await tester.runAsync(() async {
      await AutoBackupRecord.saveSuccess(defaultCompanyId, last, _driveFolder);
      await AutoBackupService().refreshStatus();
      final drive = Directory(p.join(tmp.path, 'My Drive', 'Invoiceo Backups'))
        ..createSync(recursive: true);
      final tag = BackupManager.autoBackupTag(
          await CompanyRegistryService.getOrCreateInstallationId(), defaultCompanyId);
      final made = await BackupManager().createAutomaticBackup(
          companyId: defaultCompanyId,
          companySlug: BackupManager.autoBackupSlug('Sri Murugan Traders', tag),
          folder: drive.path,
          time: DateTime(last.year, last.month, last.day, last.hour, last.minute));
      expect(await BackupManager().verifyBackup(made), isTrue);
      return made;
    }))!;
    expect(p.isWithin(tmp.path, restorePath), isTrue, reason: restorePath);
    picker
      ..path = restorePath
      ..size = File(restorePath).lengthSync();
    await openBackupSettings();
    await scrollToManual();
    await tester.tap(key('backupImportButton'));
    await settleUntil(tester, () => find.text(l10n.backupRestoreConfirmBody).evaluate().isNotEmpty);
    await tester.tap(confirm);
    await settleUntil(
        tester, () => find.text(l10n.backupRestoreSuccessTitle).evaluate().isNotEmpty,
        max: 300);
    expect(find.text(l10n.backupRestoreSuccessTitle), findsOneWidget,
        reason: 'the restore did not finish');
    final closeNow = find.widgetWithText(TextButton, l10n.backupCloseAppNowButton);
    expect(closeNow, findsOneWidget);
    // Never tapped: it calls exit(0).
    await shot(tester, 'backup-restored', {
      'dialog': dialog,
      'close_app_now': at(closeNow),
    }, [
      (closeNow, 1, _right),
    ]);
    // The restore really happened: its "Before restore" copy is in the
    // temp backup folder.
    final preCopies = (await tester.runAsync(() async =>
        Directory(p.join(tmp.path, 'backups', defaultCompanyId))
            .listSync()
            .map((e) => p.basename(e.path))
            .where((n) => n.contains('_pre_restore_'))
            .toList()))!;
    expect(preCopies, hasLength(2), reason: '$preCopies');

    if (_locale != '') Intl.defaultLocale = 'en';
    // The test framework checks this before any tearDown runs.
    debugDisableShadows = true;
  });
}
