import '../../features/settings/domain/app_settings.dart';
import '../utils/dashboard_calculator.dart';
import '../utils/financial_period.dart';
import 'reminder_planner.dart';

/// Alerta imediato (exibido quando o app é aberto ou os dados mudam).
class PlannedAlert {
  const PlannedAlert({
    required this.key,
    required this.title,
    required this.body,
  });

  /// Identifica o alerta para não repetir a mesma notificação.
  final String key;
  final String title;
  final String body;

  /// IDs de alertas ficam numa faixa separada dos lembretes agendados.
  int get id => 0x40000000 | ReminderPlanner.stableId(key);
}

/// Decide quais alertas disparar. Função pura, fácil de testar.
class AlertEvaluator {
  AlertEvaluator._();

  static List<PlannedAlert> evaluate({
    required DateTime now,
    required int year,
    required int month,
    required List<CardDebtItem> myCards,
    required List<PendingGroupDebt> pendingDebts,
    required AppSettings settings,
  }) {
    final alerts = <PlannedAlert>[];

    // Limite do cartão: só avalia o mês financeiro ATUAL (não meses navegados).
    final threshold = settings.cardLimitAlertPercent;
    final current = FinancialPeriod.currentMonth(
      now,
      settings.financialMonthStartDay,
    );
    final isCurrentPeriod = current.year == year && current.month == month;

    if (threshold != null && isCurrentPeriod) {
      for (final card in myCards) {
        final limit = card.limitInCents;
        if (!card.isMyCard || limit == null || limit <= 0) continue;

        // Aritmética inteira: evita erros de arredondamento de ponto flutuante.
        final percent = card.totalChargedInCents * 100 ~/ limit;
        if (percent >= threshold) {
          alerts.add(
            PlannedAlert(
              key: 'limit|${card.cardKey}|$year-$month',
              title: 'Limite do cartão',
              body: '${card.cardName} já usou $percent% do limite neste mês.',
            ),
          );
        }
      }
    }

    // Dívidas em grupos: no máximo um aviso por semana.
    if (settings.notifyGroupDebts) {
      final owed = pendingDebts.where((d) => d.iOwe && d.amountInCents > 0);
      if (owed.isNotEmpty) {
        final monday = DateTime(
          now.year,
          now.month,
          now.day - (now.weekday - 1),
        );
        String two(int n) => n.toString().padLeft(2, '0');
        final week = '${monday.year}${two(monday.month)}${two(monday.day)}';
        final count = owed.length;

        alerts.add(
          PlannedAlert(
            key: 'debt|$week',
            title: 'Dívidas em grupos',
            body: count == 1
                ? 'Você tem 1 pendência para pagar em grupos.'
                : 'Você tem $count pendências para pagar em grupos.',
          ),
        );
      }
    }

    return alerts;
  }
}
