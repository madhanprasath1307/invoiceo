// Invoiceo 1.0.15: bugs Invoiso fixed upstream that Invoiceo still had.
import 'package:flutter_test/flutter_test.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/models/customer.dart';
import 'package:invoiceo/models/invoice.dart';
import 'package:invoiceo/models/invoice_item.dart';
import 'package:invoiceo/models/product.dart';
import 'package:invoiceo/services/pdf/pdf_widgets.dart';
import 'package:invoiceo/utils/formatters.dart';

Product _p(String id, double price,
        {int tax = 18, bool inclusive = false, String description = ''}) =>
    Product(
        id: id,
        name: 'Item $id',
        description: description,
        price: price,
        stock: 10,
        hsncode: '',
        tax_rate: tax,
        priceIncludesTax: inclusive);

Invoice _inv(List<InvoiceItem> items,
        {TaxMode mode = TaxMode.perItem, double rate = 0}) =>
    Invoice(
      id: '1',
      customer: Customer(
          id: 'c', name: 'A', email: '', phone: '', address: '', gstin: ''),
      items: items,
      date: DateTime(2026, 12, 4),
      type: 'Invoice',
      taxRate: rate,
      taxMode: mode,
    );

void main() {
  group('tax-inclusive line discount', () {
    test('Subtotal - Discount + Tax adds up to the Total', () {
      // 1180 incl. 18% GST, 118 off (incl. tax): taxable 900, tax 162.
      final inv = _inv([
        InvoiceItem(
            product: _p('1', 1180, inclusive: true), quantity: 1, discount: 118),
      ]);
      expect(inv.grossSubtotal, closeTo(1000, 0.001));
      expect(inv.taxableDiscount, closeTo(100, 0.001));
      expect(inv.totalDiscount, closeTo(118, 0.001)); // as typed
      expect(inv.grossSubtotal - inv.taxableDiscount + inv.tax,
          closeTo(inv.total, 0.001));
    });

    test('no discount: taxable discount is 0', () {
      final inv = _inv([InvoiceItem(product: _p('1', 100), quantity: 2)]);
      expect(inv.taxableDiscount, 0);
    });
  });

  group('per-item tax with one invoice-wide rate', () {
    test('item tax columns add up to the invoice tax (tax-inclusive items)',
        () {
      final inv = _inv([
        InvoiceItem(product: _p('1', 118, inclusive: true), quantity: 3),
        InvoiceItem(product: _p('2', 250, tax: 5), quantity: 2),
      ], mode: TaxMode.global, rate: 0.18);
      final sum = inv.items.fold(0.0, (s, i) => s + inv.itemTax(i));
      expect(sum, closeTo(inv.tax, 0.001));
      // 3 x 118 incl. 18% = 300 taxable, 54 tax.
      expect(inv.itemTax(inv.items.first), closeTo(54, 0.001));
    });

    test('per-item mode keeps each item its own rate', () {
      final inv = _inv([
        InvoiceItem(product: _p('1', 100, tax: 12), quantity: 1),
      ]);
      expect(inv.itemTax(inv.items.first), closeTo(12, 0.001));
    });
  });

  test('printed Subtotal - Discount + Tax matches the printed Total', () {
    // 100 incl. 18%, 10 off: 84.75 - 8.48 + 13.73 = 90.00 (not 8.47).
    final inv = _inv([
      InvoiceItem(
          product: _p('1', 100, inclusive: true), quantity: 1, discount: 10),
    ]);
    String f(double v) => v.toStringAsFixed(2);
    expect(f(inv.taxableDiscount), '8.48');
    final sum = double.parse(f(inv.grossSubtotal)) -
        double.parse(f(inv.taxableDiscount)) +
        double.parse(f(inv.tax));
    expect(f(sum), f(inv.total));
  });

  test('round off is taken from the total as printed', () {
    expect(roundNetTotal(2.625).roundOff.toStringAsFixed(2), '0.37');
    expect(roundNetTotal(2.875).roundOff.toStringAsFixed(2), '0.12');
  });

  test('round off never prints -0.00', () {
    final r = roundNetTotal(100.0000000001);
    expect(r.rounded, 100);
    expect(r.roundOff.toStringAsFixed(2), '0.00');
    expect(roundNetTotal(99.6).roundOff.toStringAsFixed(2), '0.40');
    expect(roundNetTotal(100.4).roundOff.toStringAsFixed(2), '-0.40');
  });

  group('amount input cap', () {
    TextEditingValue v(String t) => TextEditingValue(text: t);
    String apply(String oldText, String newText) => AppFormatters
        .amountInputCap
        .formatEditUpdate(v(oldText), v(newText))
        .text;

    test('allows 10 digits before the decimal point', () {
      expect(apply('123456789', '1234567890'), '1234567890');
      expect(apply('1234567890', '1234567890.55'), '1234567890.55');
      expect(apply('1,234,567,890', '1,234,567,890.5'), '1,234,567,890.5');
    });

    test('refuses an 11th digit', () {
      expect(apply('1234567890', '12345678901'), '1234567890');
      expect(apply('-1234567890', '-12345678901'), '-1234567890');
    });

    test('a minus sign does not count', () {
      expect(apply('-123456789', '-1234567890'), '-1234567890');
    });

    test('a value already over the cap can still be shortened', () {
      expect(apply('123456789012.50', '123456789012.5'), '123456789012.5');
      expect(apply('123456789012', '12345678901'), '12345678901');
      expect(apply('123456789012', '1234567890123'), '123456789012');
    });

    test('French / Spanish cells: decimals after the comma do not count', () {
      final cap = AppFormatters.amountInputCapFor(commaDecimal: true);
      expect(cap.formatEditUpdate(v('1234567890,5'), v('1234567890,55')).text,
          '1234567890,55');
      expect(cap.formatEditUpdate(v('1234567890'), v('12345678901')).text,
          '1234567890');
    });
  });

  test('printed line description is capped at 1000 characters', () {
    final item = InvoiceItem(
        product: _p('1', 10), quantity: 1, description: 'x' * 5000);
    expect(item.printedDescription.length, 1000);
    // Counted by character like the input field: 1000 Tamil letters with
    // vowel signs (2 code units each) are not cut.
    final tamil = InvoiceItem(
        product: _p('3', 10), quantity: 1, description: 'கா' * 1000);
    expect(tamil.printedDescription, 'கா' * 1000);
    final short = InvoiceItem(
        product: _p('2', 10, description: 'Blue'), quantity: 1);
    expect(short.printedDescription, 'Blue');
  });
}
