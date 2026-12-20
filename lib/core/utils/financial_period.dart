/// Regras do "mês financeiro": período de um mês que começa em um dia
/// configurável (1 a 28) em vez de sempre no dia 1.
///
/// Convenção: o período recebe o nome do mês em que COMEÇA. Com início no
/// dia 20, "Dezembro/2026" vai de 20/12/2026 até 19/01/2027.
/// Com início no dia 1 equivale ao mês de calendário.
class FinancialPeriod {
  FinancialPeriod._();

  /// Primeiro instante do período [year]/[month].
  static DateTime start(int year, int month, int startDay) {
    return DateTime(year, month, startDay);
  }

  /// Primeiro instante do período SEGUINTE (limite exclusivo).
  static DateTime endExclusive(int year, int month, int startDay) {
    return DateTime(year, month + 1, startDay);
  }

  /// Último dia do período (inclusive), à meia-noite.
  static DateTime lastDay(int year, int month, int startDay) {
    // Dia 0 de um mês equivale ao último dia do mês anterior.
    return DateTime(year, month + 1, startDay - 1);
  }

  /// Indica se [date] pertence ao período [year]/[month].
  static bool contains(DateTime date, int year, int month, int startDay) {
    return !date.isBefore(start(year, month, startDay)) &&
        date.isBefore(endExclusive(year, month, startDay));
  }

  /// Período financeiro em que [today] se encontra, devolvido como o
  /// primeiro dia do mês que o nomeia (ex: dia 15/12 com início no dia 20
  /// cai em Novembro).
  static DateTime currentMonth(DateTime today, int startDay) {
    final monthOfPeriod = today.day >= startDay
        ? DateTime(today.year, today.month)
        : DateTime(today.year, today.month - 1);
    return DateTime(monthOfPeriod.year, monthOfPeriod.month);
  }

  /// Ex: "20/12 a 19/01".
  static String rangeLabel(int year, int month, int startDay) {
    String two(int n) => n.toString().padLeft(2, '0');
    final first = start(year, month, startDay);
    final last = lastDay(year, month, startDay);
    return '${two(first.day)}/${two(first.month)} a '
        '${two(last.day)}/${two(last.month)}';
  }
}
