import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:invoiceo/utils/csv_import.dart';

void main() {
  group('detectCsvDelimiter', () {
    test('a normal comma file stays comma, even with commas inside quotes', () {
      expect(detectCsvDelimiter('name,price,description\n"Wire, red",10,"a; b\tc"\n'), ',');
    });
    test('tab and semicolon files', () {
      expect(detectCsvDelimiter('name\thsn_code\tprice\r\nTea\t\t10\r\n'), '\t');
      expect(detectCsvDelimiter('name;price;stock\nTea;12,5;3\n'), ';');
    });
    test('a single column file is read as comma', () {
      expect(detectCsvDelimiter('name\nTea\n'), ',');
    });
    test('a quoted header with a comma inside does not count', () {
      expect(detectCsvDelimiter('"name, full"\tprice\nTea\t10\n'), '\t');
    });
  });

  group('parseCsvTable', () {
    test('comma file: quotes, CRLF, leading zeros kept as text', () {
      final t = parseCsvTable('name,hsn_code,price\r\n"Wire, red",0401,10\r\n');
      expect(t.delimiter, ',');
      expect(t.headers, ['name', 'hsn_code', 'price']);
      expect(t.rows[1], ['Wire, red', '0401', '10']);
    });
    test('tab file with a blank row and a trailing empty column', () {
      final t = parseCsvTable(' Name \tprice\t\nTea\t10\t\n\t\t\nSugar\t45\t\n');
      expect(t.delimiter, '\t');
      expect(t.headers, ['name', 'price', '']);
      expect(t.rows.where((r) => !isBlankCsvRow(r)).length, 3);
      expect(isBlankCsvRow(t.rows[2]), isTrue);
    });
    test('old Mac line ends (\\r only)', () {
      final t = parseCsvTable('name,price\rTea,10\rSugar,45');
      expect(t.rows, hasLength(3));
    });
  });

  group('decodeCsvBytes', () {
    test('UTF-8 with and without the BOM', () {
      expect(decodeCsvBytes([0xEF, 0xBB, 0xBF, ...utf8.encode('name,₹')]), 'name,₹');
      expect(decodeCsvBytes(utf8.encode('नमक,10')), 'नमक,10');
    });
    test('UTF-16 LE with a BOM (Excel "Unicode Text")', () {
      final units = 'name\tprice\nचाय\t10'.codeUnits;
      final bytes = [0xFF, 0xFE, for (final u in units) ...[u & 0xFF, u >> 8]];
      expect(decodeCsvBytes(bytes), 'name\tprice\nचाय\t10');
    });
    test('Windows-1252 bytes (Excel "CSV (Comma delimited)") do not throw', () {
      // "Café 1/2" with é = 0xE9 and a curly quote 0x92.
      final bytes = [...'Caf'.codeUnits, 0xE9, 0x92, ...',10'.codeUnits];
      expect(decodeCsvBytes(bytes), 'Café’,10');
    });
  });

  group('parseLooseNumber', () {
    void exact(String s, double v, {bool dc = false}) {
      final n = parseLooseNumber(s, decimalComma: dc);
      expect(n.value, v, reason: s);
      expect(n.exact, isTrue, reason: s);
    }

    void loose(String s, double? v) {
      final n = parseLooseNumber(s);
      expect(n.value, v, reason: s);
      expect(n.exact, isFalse, reason: s);
    }

    test('plain and formatted numbers are exact', () {
      exact('1390', 1390);
      exact(' 12.5 ', 12.5);
      exact('1,290.00', 1290);
      exact('1,00,000', 100000);
      exact('12,345,678.5', 12345678.5);
      exact('Rs. 450', 450);
      exact('Rs 450', 450);
      exact('₹450', 450);
      exact('18%', 18);
      exact('18.0', 18);
      exact('-5', -5);
      exact('12,5', 12.5, dc: true);
      exact('5.00 COI', 5);
      exact('203 PCS', 203);
      exact('270FT', 270);
      exact('10 pcs.', 10);
      exact('1,290', 1290, dc: true);
    });
    test('blank is no number, and exact (nothing to check)', () {
      final n = parseLooseNumber('  ');
      expect(n.value, isNull);
      expect(n.exact, isTrue);
    });
    test('a number with something odd after it is read, but not exact', () {
      loose('31.2.00', 31.2);
      loose('5 PCS 2', 5);
      loose('120-140', 120);
      loose('3/F', 3);
      loose('12,5', 12);
    });
    test('no number at the start', () {
      loose('abc', null);
      loose('-', null);
      loose('PCS 5', null);
      loose('NaN', null);
      loose('Infinity', null);
    });
  });

  test('formatCsvNumber', () {
    expect(formatCsvNumber(5), '5');
    expect(formatCsvNumber(31.2), '31.2');
  });
}
