import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Leading characters that make Excel/LibreOffice treat a cell as a formula.
const _csvFormulaTriggers = ['=', '+', '-', '@', '\t', '\r'];
final _csvPlainNumber = RegExp(r'^-?[\d,]*\.?\d+$');

/// Prefixes formula-like text with `'` so spreadsheets show it as text
/// instead of executing it (CSV formula injection). Plain numbers such as
/// negative amounts are left untouched.
String _neutralizeCsvFormula(String s) {
  if (s.isEmpty || !_csvFormulaTriggers.contains(s[0])) return s;
  if (_csvPlainNumber.hasMatch(s)) return s;
  return "'$s";
}

/// Reverses [_neutralizeCsvFormula] so re-importing an exported CSV
/// doesn't keep the added `'`.
String stripCsvFormulaGuard(String s) =>
    s.length > 1 && s[0] == "'" && _csvFormulaTriggers.contains(s[1])
        ? s.substring(1)
        : s;

/// Converts a list of rows to CSV with every field double-quoted.
/// Internal double quotes are escaped by doubling them (RFC 4180).
String buildQuotedCsv(List<List<dynamic>> rows) {
  return rows.map((row) {
    return row.map((cell) {
      final s = _neutralizeCsvFormula(cell.toString()).replaceAll('"', '""');
      return '"$s"';
    }).join(',');
  }).join('\n');
}

class AppFormatters {
  /// A tax percent as text for an input or a setting: "18.0", "2.5", "0.25"
  /// (3 decimals at most; one decimal used to turn 0.25 into 0.3).
  static String taxRateText(num percent) =>
      ((percent * 1000).round() / 1000).toString();

  /// The same rate as it is shown and printed: "18", "2.5", "0.125".
  static String taxRateLabel(num percent) => percent
      .toStringAsFixed(3)
      .replaceFirst(RegExp(r'\.?0+$'), '');

  /// A tax percent box: digits and one decimal mark ("2.5", or "2,5" as some
  /// people type it), at most 3 decimals. A key that does not fit is ignored
  /// and what was typed stays.
  static final TextInputFormatter taxRateInput =
      TextInputFormatter.withFunction((oldValue, newValue) =>
          RegExp(r'^\d{0,3}([.,]\d{0,3})?$').hasMatch(newValue.text)
              ? newValue
              : oldValue);

  /// A price box: digits, one dot and 2 decimals. A comma, a space or a
  /// currency sign is left out ("1,500" is 1500), and a key that does not fit
  /// is ignored. It used to empty the box, so "1,500" was saved as 500.
  static final TextInputFormatter priceInput =
      TextInputFormatter.withFunction((oldValue, newValue) {
    String clean(String t) => t.replaceAll(RegExp(r'[^0-9.]'), '');
    final text = clean(newValue.text);
    if (!RegExp(r'^\d*\.?\d{0,2}$').hasMatch(text)) return oldValue;
    if (text == newValue.text) return newValue;
    final at = newValue.selection.end;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(
          offset: at < 0
              ? text.length
              : clean(newValue.text.substring(0, at)).length),
    );
  });

  /// Amount, price, quantity and discount inputs: at most 10 digits before
  /// the decimal point. A mistyped huge value used to freeze the charts.
  /// Commas group thousands; a leading minus does not count.
  static final TextInputFormatter amountInputCap = amountInputCapFor();

  /// [amountInputCap] for a field where the comma is the decimal mark
  /// (French and Spanish table cells), so the decimals are not counted.
  static TextInputFormatter amountInputCapFor({bool commaDecimal = false}) =>
      TextInputFormatter.withFunction((oldValue, newValue) {
        String whole(String t) => (commaDecimal
                ? t.replaceAll(',', '.')
                : t.replaceAll(',', ''))
            .replaceFirst('-', '')
            .split('.')
            .first;
        final w = whole(newValue.text).length;
        if (w <= maxAmountDigits) return newValue;
        // A value saved before the cap may already be longer: edits that do
        // not make it longer (deleting, changing decimals) still go through.
        return w > whole(oldValue.text).length ? oldValue : newValue;
      });

  static const int maxAmountDigits = 10;

  static final _dateFormat = DateFormat('dd MMM yyyy');
  // ASCII digits in every language, like the PDFs (Nepali would otherwise
  // switch to Devanagari digits).
  static final _numberFormat = NumberFormat('#,##0.00', 'en_US');

  static String formatDate(DateTime? date) =>
      date != null ? _dateFormat.format(date) : 'Unknown date';

  static String formatShortDate(DateTime? date, {String pattern = 'dd/MM/yyyy'}) =>
      date != null ? DateFormat(pattern).format(date) : '-';

  static String formatAmount(double amount, String symbol) =>
      '$symbol ${_numberFormat.format(amount)}';

  /// A stock or quantity as people write it: 50 (not 50.0), 49.6, 0.25.
  /// At most 3 decimals, no thousands commas (CSV export reads it back).
  static String formatStock(num value) {
    if (!value.isFinite) return '0';
    final r = (value * 1000).round() / 1000;
    if (r == r.truncateToDouble()) return r.toInt().toString();
    return r.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
  }
}

extension StringLimit on String {
  String limit(int maxLength, {String suffix = '...'}) {
    if (length <= maxLength) return this;
    return substring(0, maxLength) + suffix;
  }
}
