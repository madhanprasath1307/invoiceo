// The dashboard's automatic-backup warning keeps its whole button label and
// message in every app language: from the narrowest banner the app allows
// (a 600 px window, lib/main.dart) to a wide one, at normal and larger system
// text, with and without the "Open Backup settings" button.
//
// Uses the app's bundled script fonts (assets/fonts) and Flutter's Roboto, so
// the widths are the real ones. Chinese has no bundled font (the app uses the
// system's), so for zh this only checks that the layout holds.
// --dart-define=BANNER_PROBE=true prints the measurements instead of checking
// them.
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoLocalizations;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:invoiceo/backup/auto_backup_service.dart';
import 'package:invoiceo/backup/backup_manager.dart';
import 'package:invoiceo/l10n/app_localizations.dart';
import 'package:invoiceo/providers/locale_provider.dart';
import 'package:invoiceo/theme/app_theme.dart';
import 'package:invoiceo/widgets/auto_backup_warning_banner.dart';

const _probe = bool.fromEnvironment('BANNER_PROBE');

/// Loads a font family, and fails the test if a file is missing: without the
/// real fonts the widths below would mean nothing.
Future<void> _font(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) fail('Missing test font: $path');
    loader.addFont(Future.value(ByteData.view(file.readAsBytesSync().buffer)));
  }
  await loader.load();
}

RenderParagraph _paragraph(WidgetTester tester, Finder f) =>
    tester.renderObject<RenderParagraph>(f);

void main() {
  setUpAll(() async {
    final root = Platform.environment['FLUTTER_ROOT'];
    if (root == null) fail('FLUTTER_ROOT is not set: run with `flutter test`.');
    final dir = '$root/bin/cache/artifacts/material_fonts';
    await _font('Roboto', [
      '$dir/Roboto-Regular.ttf',
      '$dir/Roboto-Medium.ttf',
      '$dir/Roboto-Bold.ttf',
    ]);
    for (final family in ['NotoSansTamil', 'NotoSansDevanagari', 'NotoSerifTibetan']) {
      await _font(family, ['assets/fonts/$family-Regular.ttf', 'assets/fonts/$family-Bold.ttf']);
    }
  });
  tearDown(() => AutoBackupService.status.value = null);

  // 316 px: a 600 px window less the sidebar and the dashboard's margins.
  const widths = [316.0, 400.0, 480.0, 560.0, 640.0, 800.0, 1000.0, 1280.0];
  // Normal, Windows' 125-150% "larger text", and 200%.
  const scales = [1.0, 1.3, 2.0];
  // Every reason the banner can give; "failed" shows the system's own words.
  final errors = [
    for (final code in AutoBackupErrorCode.values)
      if (code != AutoBackupErrorCode.companyChanged)
        AutoBackupError(
            code,
            code == AutoBackupErrorCode.failed
                ? 'There is not enough space on the disk.'
                : '',
            DateTime(2026, 12, 9)),
  ];

  for (final locale in AppLocalizations.supportedLocales) {
    testWidgets('the warning keeps its whole label and message: $locale', (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final l10n = lookupAppLocalizations(locale);
      for (final error in errors) {
        AutoBackupService.status.value =
            AutoBackupStatus(enabled: true, record: AutoBackupRecord(lastError: error));
        final text = l10n.autoBackupBannerMessage(autoBackupReasonText(l10n, error));
        for (final withButton in [true, false]) {
          for (final scale in scales) {
            for (final w in widths) {
              tester.view.physicalSize = Size(w + 40, 600);
              await tester.pumpWidget(MaterialApp(
                theme: AppTheme.light,
                locale: locale,
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  FallbackLocalizationsDelegate<MaterialLocalizations>(
                      GlobalMaterialLocalizations.delegate),
                  FallbackLocalizationsDelegate<WidgetsLocalizations>(
                      GlobalWidgetsLocalizations.delegate),
                  FallbackLocalizationsDelegate<CupertinoLocalizations>(
                      GlobalCupertinoLocalizations.delegate),
                ],
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: w,
                        child: AutoBackupWarningBanner(onOpenSettings: withButton ? () {} : null),
                      ),
                    ),
                  ),
                ),
              ));
              await tester.pump();
              final where = '$locale, ${error.code.name}, ${w.round()} px, text x$scale'
                  '${withButton ? '' : ', no button'}';
              expect(tester.takeException(), isNull, reason: where);

              final banner = tester.getRect(find.byKey(const ValueKey('autoBackupWarningBanner')));
              final message = _paragraph(tester, find.text(text));
              final button = find.byKey(const ValueKey('autoBackupWarningOpen'));
              if (!withButton) {
                expect(button, findsNothing, reason: where);
                if (_probe) {
                  // ignore: avoid_print
                  print('$where | message ${message.size.width.round()}x'
                      '${message.size.height.round()} cut=${message.didExceedMaxLines}');
                } else {
                  expect(message.didExceedMaxLines, isFalse, reason: 'message cut: $where');
                }
                continue;
              }
              final label = _paragraph(
                  tester, find.descendant(of: button, matching: find.byType(RichText)));
              final k = tester.getRect(button);
              // The banner's content area: 14 px padding inside a 1 px border.
              final content = banner.deflate(15);
              if (_probe) {
                // ignore: avoid_print
                print('$where | label ${label.size.width.round()}x${label.size.height.round()}'
                    ' cut=${label.didExceedMaxLines} | message ${message.size.width.round()}'
                    'x${message.size.height.round()} cut=${message.didExceedMaxLines}'
                    ' | banner ${banner.height.round()} high'
                    ' | stacked=${k.top > tester.getRect(find.text(text)).bottom - 1}');
                continue;
              }
              expect(label.didExceedMaxLines, isFalse, reason: 'button label cut: $where');
              expect(message.didExceedMaxLines, isFalse, reason: 'message cut: $where');
              expect(
                  k.left >= content.left - 0.5 &&
                      k.right <= content.right + 0.5 &&
                      k.top >= banner.top &&
                      k.bottom <= banner.bottom,
                  isTrue,
                  reason: 'button outside the banner: $where');
            }
          }
        }
      }
    });
  }
}
