import 'dart:convert';

import 'package:csv/csv.dart';

/// Reading a CSV file that a customer made, usually in Excel.
///
/// Excel saves "CSV" in more than one way: "CSV UTF-8 (Comma delimited)",
/// "CSV (Comma delimited)" (Windows code page, and `;` between columns on
/// computers set to a language that writes 12,5 for 12.5), "Text (Tab
/// delimited)" and "Unicode Text" (tabs, UTF-16). People rename any of them to
/// .csv. These helpers read all of them the same way.

/// The file's text: UTF-8 (with or without the BOM Excel adds), UTF-16 with a
/// BOM ("Unicode Text"), or, when the bytes are not valid UTF-8, the Windows
/// code page Excel's plain "CSV (Comma delimited)" uses.
String decodeCsvBytes(List<int> bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _utf16(bytes.sublist(2), littleEndian: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _utf16(bytes.sublist(2), littleEndian: false);
  }
  final body = bytes.length >= 3 &&
          bytes[0] == 0xEF &&
          bytes[1] == 0xBB &&
          bytes[2] == 0xBF
      ? bytes.sublist(3)
      : bytes;
  try {
    return const Utf8Decoder().convert(body);
  } on FormatException {
    return String.fromCharCodes(body.map(_cp1252));
  }
}

String _utf16(List<int> b, {required bool littleEndian}) {
  final units = <int>[];
  for (var i = 0; i + 1 < b.length; i += 2) {
    units.add(littleEndian ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1]);
  }
  return String.fromCharCodes(units);
}

// Windows-1252 bytes 0x80-0x9F (quotes, dashes, the euro sign); the rest are
// the same as Latin-1.
const _cp1252High = <int, int>{
  0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026,
  0x86: 0x2020, 0x87: 0x2021, 0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160,
  0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018, 0x92: 0x2019,
  0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014,
  0x98: 0x02DC, 0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153,
  0x9E: 0x017E, 0x9F: 0x0178,
};
int _cp1252(int b) => _cp1252High[b] ?? b;

/// The character between columns: whichever of comma, tab and semicolon the
/// first line (the column names) has most of, outside quotes. Column names
/// never contain these, so a normal comma file is always read as commas.
String detectCsvDelimiter(String text) {
  final counts = {',': 0, '\t': 0, ';': 0};
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == '"') {
      quoted = !quoted;
    } else if (!quoted && (c == '\n' || c == '\r')) {
      break;
    } else if (!quoted && counts.containsKey(c)) {
      counts[c] = counts[c]! + 1;
    }
  }
  var best = ',';
  for (final d in const ['\t', ';']) {
    if (counts[d]! > counts[best]!) best = d;
  }
  return best;
}

/// A CSV file read into rows (every cell as text, so codes keep a leading 0),
/// whatever the column separator and line ends.
class CsvTable {
  CsvTable(this.rows, this.delimiter);

  final List<List<String>> rows;

  /// ',', '\t' or ';'. A `;` file comes from a computer that writes 12,5 for
  /// 12.5, so its numbers are read that way.
  final String delimiter;

  bool get decimalComma => delimiter == ';';

  /// The first row's cells, trimmed and lower case (the column names).
  List<String> get headers =>
      rows.isEmpty ? const [] : [for (final h in rows.first) h.trim().toLowerCase()];
}

CsvTable parseCsvTable(String text) {
  final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final delimiter = detectCsvDelimiter(normalized);
  final rows = CsvToListConverter(
    fieldDelimiter: delimiter,
    eol: '\n',
    shouldParseNumbers: false,
  ).convert(normalized);
  return CsvTable(
    [for (final r in rows) [for (final c in r) c.toString()]],
    delimiter,
  );
}

/// True for a row with nothing in any cell (a blank line, or Excel's empty
/// row at the end). The import skips it without an error.
bool isBlankCsvRow(List<Object?> row) =>
    row.every((c) => (c?.toString() ?? '').trim().isEmpty);

/// A number read from a cell typed by a person.
class LooseNumber {
  const LooseNumber(this.value, {required this.exact});

  /// The number, or null when the cell has none at the start.
  final double? value;

  /// False when something was dropped to read it: a unit ("5.00 COI"), a
  /// second dot ("31.2.00"), a range ("120-140"), "/F" and so on. The import
  /// tells the user so they can check the row.
  final bool exact;
}

final _grouped = RegExp(r'^\d{1,3}(,\d{2,3})+(\.\d+)?$');
final _decimalComma = RegExp(r'^\d+,\d{1,2}$');
final _leading = RegExp(r'^[+-]?(\d+(\.\d*)?|\.\d+)');
final _unitOnly = RegExp(r'^[A-Za-z]+\.?$');

/// Reads "1390", "1,290.00", "1,00,000" (Indian grouping), "Rs. 450", "₹450",
/// "18%", and with [decimalComma] (a `;` file) "12,5". Text after the number
/// is dropped: a unit ("5.00 COI", "270FT") quietly, anything else reported
/// through [LooseNumber.exact].
LooseNumber parseLooseNumber(String raw, {bool decimalComma = false}) {
  var s = raw.trim();
  if (s.isEmpty) return const LooseNumber(null, exact: true);
  final currency = RegExp(r'^(rs\.?|inr|₹)\s*', caseSensitive: false);
  if (currency.hasMatch(s)) s = s.replaceFirst(currency, '');
  if (s.endsWith('%')) s = s.substring(0, s.length - 1).trim();
  if (decimalComma && _decimalComma.hasMatch(s)) {
    s = s.replaceAll(',', '.');
  } else if (_grouped.hasMatch(s)) {
    s = s.replaceAll(',', '');
  }
  final whole = double.tryParse(s);
  // "NaN" / "Infinity" are not numbers a person means.
  if (whole != null && whole.isFinite) return LooseNumber(whole, exact: true);
  final m = _leading.firstMatch(s);
  final v = m == null ? null : double.tryParse(m.group(0)!);
  if (v == null || !v.isFinite) return const LooseNumber(null, exact: false);
  // Only a unit after the number ("5.00 COI", "203 PCS", "270FT"): nothing
  // to check. Anything else ("31.2.00", "120-140", "3/F") is.
  final rest = s.substring(m!.end).trim();
  return LooseNumber(v, exact: _unitOnly.hasMatch(rest));
}

/// A number as the import notes show it: 5 rather than 5.0.
String formatCsvNumber(double v) =>
    v == v.roundToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();
