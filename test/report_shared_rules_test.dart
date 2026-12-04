import 'package:flutter_test/flutter_test.dart';
import 'package:invoiceo/common/common.dart';
import 'package:invoiceo/domain/customer_identity.dart';
import 'package:invoiceo/domain/invoice_totals_calculator.dart';
import 'package:invoiceo/domain/payment_receipt_numbers.dart';
import 'package:invoiceo/utils/app_date.dart';
import 'package:invoiceo/utils/formatters.dart';

void main() {
  group('InvoiceTotalsCalculator', () {
    test('calculates line totals with flat and per-unit discounts', () {
      final flat = InvoiceTotalsCalculator.line(
        price: 100,
        quantity: 2,
        discount: 15,
        discountPerUnit: false,
        extraCost: 5,
        taxRatePercent: 10,
      );
      expect(flat.grossTotal, 205);
      expect(flat.discountTotal, 15);
      expect(flat.lineTotal, 190);
      expect(flat.itemTax, 19);

      final perUnit = InvoiceTotalsCalculator.line(
        price: 100,
        quantity: 2,
        discount: 15,
        discountPerUnit: true,
        extraCost: 5,
      );
      expect(perUnit.discountTotal, 30);
      expect(perUnit.lineTotal, 175);
    });

    test('keeps fraction and percent global tax rates explicit', () {
      final line = InvoiceTotalsCalculator.line(
        price: 100,
        quantity: 2,
        discount: 0,
        discountPerUnit: false,
      );

      final uiTotals = InvoiceTotalsCalculator.totals(
        lines: [line],
        taxMode: TaxMode.global,
        globalTaxRate: 0.18,
        globalTaxRateFormat: TaxRateFormat.fraction,
      );
      final dbTotals = InvoiceTotalsCalculator.totals(
        lines: [line],
        taxMode: TaxMode.global,
        globalTaxRate: 18,
        globalTaxRateFormat: TaxRateFormat.percent,
      );

      expect(uiTotals.tax, 36);
      expect(dbTotals.tax, 36);
    });
  });

  group('PaymentReceiptNumbers', () {
    test('uses the highest existing suffix with the same prefix', () {
      expect(
        PaymentReceiptNumbers.nextReceiptNumber(
          prefix: 'INV-7',
          existingReceiptNumbers: ['INV-7-R1', 'INV-7-R9', 'INV-70-R50', 'bad', null],
        ),
        'INV-7-R10',
      );
    });

    test('a bill keeps the prefix of its latest receipt, else its number', () {
      expect(
          PaymentReceiptNumbers.receiptPrefix(
              billLabel: '00000001', billReceiptNumbers: ['00000002-R1', '00000002-R2']),
          '00000002');
      expect(
          PaymentReceiptNumbers.receiptPrefix(billLabel: '00000001', billReceiptNumbers: []),
          '00000001');
    });
  });

  group('CustomerIdentity', () {
    test('prefers stable id and falls back to displayable name', () {
      expect(CustomerIdentity.key(id: ' C-1 ', name: 'Acme'), 'C-1');
      expect(CustomerIdentity.key(id: '', name: ' Acme '), 'Acme');
      expect(CustomerIdentity.displayName('  '), CustomerIdentity.unknownName);
    });
  });

  group('AppDate', () {
    test('creates stable date-only keys without timestamp splitting', () {
      expect(AppDate.dateKey(DateTime(2026, 5, 3, 14, 20)), '2026-05-03');
    });
  });

  group('buildQuotedCsv', () {
    test('quotes every cell and escapes quotes', () {
      expect(
        buildQuotedCsv([
          ['Name', 'Notes'],
          ['A, B', 'He said "paid"'],
        ]),
        '"Name","Notes"\n"A, B","He said ""paid"""',
      );
    });
  });
}
