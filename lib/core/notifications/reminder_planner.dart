import 'dart:math' as math;

import '../../features/finance/domain/fixed_expense.dart';
import '../../features/payment_methods/domain/payment_method.dart';
import '../../features/settings/domain/app_settings.dart';

/// Lembrete agendado para uma data/hora futura.
class PlannedReminder {
  const PlannedReminder({
    required this.id,
    required this.when,
    required this.title,
    required this.body,
  });

  final int id;
  final DateTime when;
  final String title;
  final String body;
}

/// Calcula quais lembretes de vencimento devem estar agendados.
/// Função pura (sem plugins), por isso fácil de testar.
///
/// Os textos NÃO trazem valores em R$, para não expor dinheiro na tela
/// de bloqueio do aparelho.
class ReminderPlanner {
  ReminderPlanner._();

  /// Quantos meses à frente agendar a partir do mês atual.
  static const int monthsAhead = 3;

  /// Hora local do lembrete.
  static const int reminderHour = 9;

  /// iOS aceita no máximo 64 notificações pendentes por app.
  static const int maxReminders = 60;

  /// Faixa de IDs de lembretes agendados (os alertas imediatos usam outra).
  static int stableId(String key) {
    // FNV-1a de 32 bits, estável entre execuções.
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash & 0x3fffffff;
  }

  static List<PlannedReminder> plan({
    required DateTime now,
    required AppSettings settings,
    required List<FixedExpense> fixedExpenses,
    required List<PaymentMethod> paymentMethods,
  }) {
    final reminders = <PlannedReminder>[];

    for (var offset = 0; offset <= monthsAhead; offset++) {
      final monthRef = DateTime(now.year, now.month + offset);
      final year = monthRef.year;
      final month = monthRef.month;

      if (settings.notifyFixedDue) {
        for (final fixed in fixedExpenses) {
          if (!fixed.isActive || !fixed.appliesToMonth(year, month)) continue;

          final due = _dueDate(year, month, fixed.dueDay);
          final reminder = _build(
            now: now,
            due: due,
            leadDays: settings.fixedDueLeadDays,
            key: 'fixed|${fixed.id}|$year-$month',
            title: 'Gasto fixo a vencer',
            subject: fixed.title,
          );
          if (reminder != null) reminders.add(reminder);
        }
      }

      if (settings.notifyCardDue) {
        for (final method in paymentMethods) {
          final dueDay = method.dueDay;
          if (method.isGroupMethod ||
              method.type != PaymentMethodType.creditCard ||
              dueDay == null) {
            continue;
          }

          final due = _dueDate(year, month, dueDay);
          final reminder = _build(
            now: now,
            due: due,
            leadDays: settings.cardDueLeadDays,
            key: 'card|${method.id}|$year-$month',
            title: 'Fatura do cartão a vencer',
            subject: method.name,
          );
          if (reminder != null) reminders.add(reminder);
        }
      }
    }

    reminders.sort((a, b) => a.when.compareTo(b.when));
    return reminders.take(maxReminders).toList();
  }

  static DateTime _dueDate(int year, int month, int dueDay) {
    final lastDay = DateTime(year, month + 1, 0).day;
    return DateTime(year, month, math.min(math.max(dueDay, 1), lastDay));
  }

  static PlannedReminder? _build({
    required DateTime now,
    required DateTime due,
    required int leadDays,
    required String key,
    required String title,
    required String subject,
  }) {
    final when = DateTime(
      due.year,
      due.month,
      due.day - leadDays,
      reminderHour,
    );
    if (!when.isAfter(now)) return null;

    String two(int n) => n.toString().padLeft(2, '0');
    final dueLabel = '${two(due.day)}/${two(due.month)}';
    final body = switch (leadDays) {
      0 => '$subject vence hoje.',
      1 => '$subject vence amanhã ($dueLabel).',
      _ => '$subject vence em $leadDays dias ($dueLabel).',
    };

    return PlannedReminder(
      id: stableId(key),
      when: when,
      title: title,
      body: body,
    );
  }
}
