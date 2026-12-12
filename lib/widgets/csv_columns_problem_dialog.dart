import 'package:flutter/material.dart';
import 'package:invoiceo/l10n/app_localizations.dart';

/// The import could not use the file's first row as column names. Shows the
/// problem, what the first row actually holds, and how to save the file from
/// Excel, so the user can fix the file without asking for help.
Future<void> showCsvColumnsProblemDialog(
  BuildContext context, {
  required String problem,
  required List<String> firstRow,
}) {
  final l10n = AppLocalizations.of(context)!;
  final cells = [
    for (final c in firstRow)
      if (c.trim().isNotEmpty) c.trim(),
  ];
  // A long title row or a whole line in one cell: show the start of it.
  String short(String s) => s.length > 60 ? '${s.substring(0, 60)}…' : s;
  final shown = cells.take(20).map(short).toList();
  final scheme = Theme.of(context).colorScheme;
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.error_outline, color: scheme.error),
          const SizedBox(width: 10),
          Expanded(child: Text(l10n.csvColumnsProblemTitle)),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(problem,
                  style: TextStyle(
                      color: scheme.error, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              Text(l10n.csvColumnsFoundLabel,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                Text(l10n.csvColumnsFoundNone)
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in shown)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(c,
                            style: const TextStyle(
                                fontFamily: 'monospace', fontSize: 13)),
                      ),
                    if (cells.length > shown.length)
                      Text('+${cells.length - shown.length}'),
                  ],
                ),
              const SizedBox(height: 16),
              Text(l10n.csvFirstRowColumnsHint),
              const SizedBox(height: 8),
              Text(l10n.csvExcelSaveNote),
            ],
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(l10n.actionOk),
        ),
      ],
    ),
  );
}
