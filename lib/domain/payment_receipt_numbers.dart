import 'package:invoiceo/models/invoice.dart';

/// Payment receipt numbers: "<bill number>-R<n>".
///
/// Before 1.0.15 the part before "-R" was the bill's internal id, which is
/// one sequence shared by invoices, quotations and receipts, so it could
/// differ from the number printed on the bill. Saved receipts are never
/// renumbered: a bill that already has receipts keeps using their prefix,
/// and the suffix is taken across every receipt with the same prefix, so a
/// new number never repeats an old one.
class PaymentReceiptNumbers {
  const PaymentReceiptNumbers._();

  /// The number printed on the bill: its custom number when it shows one,
  /// else its bill number (the internal id on bills from before numbering).
  static String billLabel(Invoice invoice) {
    if (invoice.hideInvoiceNumber) {
      final custom = invoice.customInvoiceNumber?.trim();
      if (custom != null && custom.isNotEmpty) return custom;
    }
    return invoice.invoiceNumber ?? invoice.id;
  }

  /// The part of [receiptNumber] before its last "-R", or null.
  static String? prefixOf(String? receiptNumber) {
    if (receiptNumber == null) return null;
    final dashR = receiptNumber.lastIndexOf('-R');
    return dashR == -1 ? null : receiptNumber.substring(0, dashR);
  }

  static int _suffixOf(String receiptNumber) {
    final dashR = receiptNumber.lastIndexOf('-R');
    if (dashR == -1) return 0;
    return int.tryParse(receiptNumber.substring(dashR + 2)) ?? 0;
  }

  static int maxReceiptSuffix(Iterable<String?> receiptNumbers) {
    var maxSuffix = 0;
    for (final receiptNumber in receiptNumbers) {
      if (receiptNumber == null) continue;
      final suffix = _suffixOf(receiptNumber);
      if (suffix > maxSuffix) maxSuffix = suffix;
    }
    return maxSuffix;
  }

  /// The prefix for a bill's next receipt: the one its latest receipt used
  /// (a bill paid before 1.0.15 keeps one numbering style), else
  /// [billLabel].
  static String receiptPrefix({
    required String billLabel,
    required Iterable<String?> billReceiptNumbers,
  }) {
    String? prefix;
    var best = -1;
    for (final r in billReceiptNumbers) {
      final p = prefixOf(r);
      if (p == null || p.isEmpty) continue;
      final s = _suffixOf(r!);
      if (s > best) {
        best = s;
        prefix = p;
      }
    }
    return prefix ?? billLabel;
  }

  /// "[prefix]-R<n>", n one above the highest suffix among
  /// [existingReceiptNumbers] that have exactly this prefix.
  static String nextReceiptNumber({
    required String prefix,
    required Iterable<String?> existingReceiptNumbers,
  }) {
    final same = existingReceiptNumbers.where((r) => prefixOf(r) == prefix);
    return '$prefix-R${maxReceiptSuffix(same) + 1}';
  }
}
