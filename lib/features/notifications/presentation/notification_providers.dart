import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/notifications/alert_evaluator.dart';
import '../../../core/notifications/notification_service.dart';
import '../../../core/notifications/reminder_planner.dart';
import '../../dashboard/presentation/dashboard_providers.dart';
import '../../finance/domain/fixed_expense.dart';
import '../../finance/presentation/finance_providers.dart';
import '../../payment_methods/domain/payment_method.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';
import '../../settings/presentation/local_settings_providers.dart';
import '../../settings/presentation/settings_providers.dart';

final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});

const String _sentKeysPref = 'notifications.sent_keys';
const int _maxSentKeys = 200;

/// Mantém os lembretes agendados em dia e dispara alertas imediatos.
/// Observado pela Home (como o serviço de sincronização de recibos), então
/// só fica ativo enquanto há usuário logado.
final notificationCoordinatorProvider = Provider<void>((ref) {
  final service = ref.watch(notificationServiceProvider);
  if (!service.isSupported) return;

  final settings = ref.watch(appSettingsProvider);
  final fixed =
      ref.watch(fixedExpensesProvider).value ?? const <FixedExpense>[];
  final methods =
      ref.watch(paymentMethodsProvider).value ?? const <PaymentMethod>[];
  final prefs = ref.watch(sharedPreferencesProvider);

  // 1) Lembretes de vencimento: reagendados sempre que os dados mudam.
  final planned = ReminderPlanner.plan(
    now: DateTime.now(),
    settings: settings,
    fixedExpenses: fixed,
    paymentMethods: methods,
  );
  unawaited(
    service.enqueue(() async {
      await service.init();
      await service.scheduleAll(planned);
    }),
  );

  // Ao sair da conta (ou antes de reagendar), limpa os lembretes pendentes.
  ref.onDispose(() => unawaited(service.enqueue(service.cancelAllScheduled)));

  // 2) Alertas imediatos (limite do cartão e dívidas), sem repetição.
  ref.listen(dashboardSummaryProvider, (_, next) {
    final summary = next.value;
    if (summary == null) return;

    final alerts = AlertEvaluator.evaluate(
      now: DateTime.now(),
      year: summary.year,
      month: summary.month,
      myCards: summary.myCards,
      pendingDebts: summary.pendingGroupDebts,
      settings: settings,
    );
    if (alerts.isEmpty) return;

    unawaited(service.enqueue(() => _deliver(service, prefs, alerts)));
  }, fireImmediately: true);
});

Future<void> _deliver(
  NotificationService service,
  SharedPreferences prefs,
  List<PlannedAlert> alerts,
) async {
  final sent = List<String>.of(prefs.getStringList(_sentKeysPref) ?? const []);

  for (final alert in alerts) {
    if (sent.contains(alert.key)) continue;
    await service.show(id: alert.id, title: alert.title, body: alert.body);
    sent.add(alert.key);
  }

  final trimmed = sent.length > _maxSentKeys
      ? sent.sublist(sent.length - _maxSentKeys)
      : sent;
  await prefs.setStringList(_sentKeysPref, trimmed);
}