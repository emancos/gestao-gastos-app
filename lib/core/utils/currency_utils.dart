import 'package:intl/intl.dart';

class CurrencyUtils {
  CurrencyUtils._();

  static final NumberFormat _brlFormatter = NumberFormat.currency(
    locale: 'pt_BR',
    symbol: 'R\$',
    decimalDigits: 2,
  );

  /// Texto exibido no lugar dos valores quando [hideValues] está ativo.
  static const String maskedValue = 'R\$ •••••';

  /// Quando `true`, [formatCents] devolve [maskedValue] em vez do valor.
  /// É controlado pela preferência "Ocultar valores" (veja
  /// `LocalSettingsController`) e não afeta campos de edição
  /// ([formatCentsForInput]).
  static bool hideValues = false;

  /// Formata centavos para exibição em Real brasileiro.
  /// Ex: 123456 -> "R$ 1.234,56" | -500 -> "-R$ 5,00"
  /// Com [hideValues] ativo, devolve [maskedValue].
  static String formatCents(int cents) {
    if (hideValues) return maskedValue;
    final isNegative = cents < 0;
    final absValue = cents.abs() / 100.0;
    final formatted = _brlFormatter.format(absValue);
    return isNegative ? '-$formatted' : formatted;
  }

  /// Formata centavos para preencher campos de edição sem o símbolo "R$".
  /// Ex: 1250 -> "12,50"
  static String formatCentsForInput(int cents) {
    final isNegative = cents < 0;
    final absCents = cents.abs();
    final reais = absCents ~/ 100;
    final centavos = (absCents % 100).toString().padLeft(2, '0');
    return '${isNegative ? '-' : ''}$reais,$centavos';
  }

  /// Converte texto digitado pelo usuário em centavos (int) sem erro de ponto flutuante.
  /// Aceita formatos como: "100", "100,5", "100,50", "1.234,56", "R$ 45,90".
  /// Retorna `null` se o texto for inválido.
  static int? parseToCents(String rawInput) {
    final cleaned = rawInput.replaceAll('R\$', '').replaceAll(' ', '').trim();

    if (cleaned.isEmpty) return null;

    // Se houver vírgula, assumimos padrão pt-BR (ponto = milhar, vírgula = decimal)
    String normalized;
    if (cleaned.contains(',')) {
      normalized = cleaned.replaceAll('.', '').replaceAll(',', '.');
    } else {
      // Se houver apenas um ponto com até 2 dígitos após ele, trata como decimal (ex: "12.50")
      final dotParts = cleaned.split('.');
      if (dotParts.length == 2 && dotParts[1].length <= 2) {
        normalized = cleaned;
      } else {
        // Caso contrário, trata pontos como separador de milhar (ex: "1.000")
        normalized = cleaned.replaceAll('.', '');
      }
    }

    final isNegative = normalized.startsWith('-');
    if (isNegative) {
      normalized = normalized.substring(1);
    }

    final parts = normalized.split('.');
    if (parts.length > 2) return null;

    final reaisPart = parts[0].isEmpty ? '0' : parts[0];
    final centavosRaw = parts.length == 2 ? parts[1] : '00';

    if (!RegExp(r'^\d+$').hasMatch(reaisPart)) return null;
    if (centavosRaw.isNotEmpty && !RegExp(r'^\d+$').hasMatch(centavosRaw)) {
      return null;
    }
    if (centavosRaw.length > 2) return null;

    final reais = int.tryParse(reaisPart);
    final centavos = int.tryParse(centavosRaw.padRight(2, '0'));
    if (reais == null || centavos == null) return null;

    final totalCents = (reais * 100) + centavos;
    return isNegative ? -totalCents : totalCents;
  }
}
