import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:invoiceo/backup/auto_backup_service.dart';
import 'package:invoiceo/backup/backup_manager.dart';
import 'package:invoiceo/l10n/app_localizations.dart';

/// Why an automatic backup failed, in the app's language. An unknown error
/// shows its own (system) text.
String autoBackupReasonText(AppLocalizations l10n, AutoBackupError error) =>
    switch (error.code) {
      AutoBackupErrorCode.folderMissing => l10n.autoBackupReasonFolderMissing,
      AutoBackupErrorCode.folderNotWritable => l10n.autoBackupReasonNotWritable,
      AutoBackupErrorCode.accessLost => l10n.autoBackupReasonAccessLost,
      AutoBackupErrorCode.invalidCopy => l10n.autoBackupReasonInvalidCopy,
      _ => error.detail.isEmpty ? l10n.autoBackupReasonInvalidCopy : error.detail,
    };

/// Slim warning on the dashboard (Modern and Standard) when automatic backup
/// is on and its last attempt for the active company failed. Shows nothing
/// otherwise. [onOpenSettings] opens Settings > Backup (null = no button,
/// e.g. for a user who cannot open Settings).
///
/// The button keeps its whole label in every language. Beside the message it
/// may take up to [_buttonShare] of the banner and wrap to two lines; when the
/// label or the message would then need more than two lines (long Tamil words,
/// a narrow window, larger system text), the button moves under the message,
/// where both may wrap further.
class AutoBackupWarningBanner extends StatelessWidget {
  const AutoBackupWarningBanner({
    super.key,
    this.onOpenSettings,
    this.margin = EdgeInsets.zero,
  });

  final VoidCallback? onOpenSettings;
  final EdgeInsetsGeometry margin;

  static const double _buttonShare = 0.45;

  // The icon, the gap after it, and the gap before the button.
  static const double _iconRoom = 18 + 10 + 8;

  // A TextButton's own side padding (Material 3, 12 each side; less with
  // larger text, so this errs towards moving the button under the message).
  static const double _buttonPadding = 24;

  // The message's line limit when it has the banner's width to itself (no
  // button beside it): room for long reasons with larger system text, without
  // letting an unusually long system error push the dashboard away.
  static const int _moreLines = 8;

  /// Whether the button's [label] and the [message] each fit in two lines
  /// side by side, in a banner whose content is [width] wide. Measured with
  /// the same styles the texts are drawn with.
  static bool _fitsBeside(BuildContext context, double width, String message,
      TextStyle messageStyle, String label, TextStyle labelStyle) {
    final scaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final labelPainter = TextPainter(
      text: TextSpan(text: label, style: labelStyle),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 1,
    )..layout();
    final cap = width * _buttonShare;
    final button = math.min(labelPainter.width + _buttonPadding, cap);
    var labelFits = true;
    if (labelPainter.width + _buttonPadding > cap) {
      // The label wraps inside the capped button: two lines at most.
      labelPainter
        ..maxLines = 2
        ..layout(maxWidth: math.max(0, cap - _buttonPadding));
      labelFits = !labelPainter.didExceedMaxLines;
    }
    labelPainter.dispose();
    if (!labelFits) return false;
    final room = width - _iconRoom - button;
    if (room <= 0) return false;
    final messagePainter = TextPainter(
      text: TextSpan(text: message, style: messageStyle),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      maxLines: 2,
    )..layout(maxWidth: room);
    final fits = !messagePainter.didExceedMaxLines;
    messagePainter.dispose();
    return fits;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AutoBackupStatus?>(
      valueListenable: AutoBackupService.status,
      builder: (context, status, _) {
        final error = status?.record.lastError;
        if (status == null || !status.showWarning || error == null) {
          return const SizedBox.shrink();
        }
        final l10n = AppLocalizations.of(context)!;
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final fg = scheme.onErrorContainer;
        final icon = Icon(Icons.cloud_off_outlined, size: 18, color: fg);
        final text =
            l10n.autoBackupBannerMessage(autoBackupReasonText(l10n, error));
        final messageStyle =
            TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg);
        final labelStyle = theme.textTheme.labelLarge
                ?.copyWith(fontSize: 13, fontWeight: FontWeight.w700) ??
            const TextStyle(fontSize: 13, fontWeight: FontWeight.w700);
        Text message(int lines) => Text(text,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: messageStyle);
        // [labelLines] null: the label wraps as far as it needs (under the
        // message); 2 beside it, where _fitsBeside has checked it fits.
        Widget button(int? labelLines) => TextButton(
              key: const ValueKey('autoBackupWarningOpen'),
              onPressed: onOpenSettings,
              style: TextButton.styleFrom(
                foregroundColor: fg,
                visualDensity: VisualDensity.compact,
                // From the theme, so Tamil, Hindi and Tibetan keep the app's
                // bundled fonts (a bare TextStyle here would drop them).
                textStyle: labelStyle,
              ),
              child: Text(l10n.autoBackupBannerAction,
                  maxLines: labelLines,
                  overflow: labelLines == null ? null : TextOverflow.ellipsis,
                  textAlign: TextAlign.center),
            );
        return Container(
          key: const ValueKey('autoBackupWarningBanner'),
          margin: margin,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: scheme.error.withValues(alpha: 0.35)),
          ),
          child: LayoutBuilder(
            builder: (context, c) {
              if (onOpenSettings == null) {
                // No button: the message has the whole width.
                return Row(children: [
                  icon,
                  const SizedBox(width: 10),
                  Expanded(child: message(_moreLines)),
                ]);
              }
              final stacked = !_fitsBeside(
                  context,
                  c.maxWidth,
                  text,
                  DefaultTextStyle.of(context).style.merge(messageStyle),
                  l10n.autoBackupBannerAction,
                  labelStyle);
              if (stacked) {
                // The message gets the whole line, the button sits under it.
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                        padding: const EdgeInsets.only(top: 6), child: icon),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: message(_moreLines),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: button(null),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  icon,
                  const SizedBox(width: 10),
                  Expanded(child: message(2)),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: c.maxWidth * _buttonShare),
                    child: button(2),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
