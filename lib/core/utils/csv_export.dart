/// Geração de CSV compatível com Excel em português (separador `;`,
/// decimal com vírgula, UTF-8 com BOM).
class CsvExport {
  CsvExport._();

  static const String separator = ';';
  static const String _bom = '\uFEFF';

  /// Monta o conteúdo do arquivo CSV.
  static String build({
    required List<String> headers,
    required List<List<String>> rows,
  }) {
    final buffer = StringBuffer(_bom);
    buffer.write(headers.map(_escape).join(separator));
    for (final row in rows) {
      buffer.write('\r\n');
      buffer.write(row.map(_escape).join(separator));
    }
    buffer.write('\r\n');
    return buffer.toString();
  }

  /// Centavos -> "1234,56" (sem símbolo, sem separador de milhar).
  static String money(int cents) {
    final negative = cents < 0;
    final abs = cents.abs();
    final reais = abs ~/ 100;
    final centavos = (abs % 100).toString().padLeft(2, '0');
    return '${negative ? '-' : ''}$reais,$centavos';
  }

  /// Data no formato dd/MM/yyyy.
  static String date(DateTime value) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(value.day)}/${two(value.month)}/${value.year}';
  }

  static String _escape(String value) {
    // Protege contra "injeção de fórmula" ao abrir no Excel/Planilhas.
    var text = value;
    if (text.isNotEmpty && '=+-@'.contains(text[0]) && !_isNumeric(text)) {
      text = "'$text";
    }

    final needsQuotes =
        text.contains(separator) ||
        text.contains('"') ||
        text.contains('\n') ||
        text.contains('\r');
    if (!needsQuotes) return text;
    return '"${text.replaceAll('"', '""')}"';
  }

  static bool _isNumeric(String text) {
    return RegExp(r'^-?\d+(,\d+)?$').hasMatch(text);
  }
}
