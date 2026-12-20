import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/csv_export.dart';

void main() {
  group('CsvExport', () {
    test('formata dinheiro com vírgula e sinal', () {
      expect(CsvExport.money(123456), '1234,56');
      expect(CsvExport.money(5), '0,05');
      expect(CsvExport.money(0), '0,00');
      expect(CsvExport.money(-500), '-5,00');
    });

    test('formata data em dd/MM/yyyy', () {
      expect(CsvExport.date(DateTime(2026, 3, 7)), '07/03/2026');
    });

    test('começa com BOM e usa ; e quebras de linha CRLF', () {
      final csv = CsvExport.build(
        headers: const ['A', 'B'],
        rows: const [
          ['1', '2'],
          ['3', '4'],
        ],
      );

      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, '\uFEFFA;B\r\n1;2\r\n3;4\r\n');
    });

    test('protege separador, aspas e quebras de linha', () {
      final csv = CsvExport.build(
        headers: const ['Texto'],
        rows: const [
          ['a;b'],
          ['diz "oi"'],
          ['linha1\nlinha2'],
        ],
      );

      expect(csv, contains('"a;b"'));
      expect(csv, contains('"diz ""oi"""'));
      expect(csv, contains('"linha1\nlinha2"'));
    });

    test('neutraliza fórmulas mas preserva números negativos', () {
      final csv = CsvExport.build(
        headers: const ['Texto'],
        rows: const [
          ['=SOMA(A1:A2)'],
          ['@cmd'],
          ['-5,00'],
        ],
      );

      expect(csv, contains("'=SOMA(A1:A2)"));
      expect(csv, contains("'@cmd"));
      expect(csv, contains('\r\n-5,00\r\n'));
    });
  });
}
