import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'reminder_planner.dart';

/// Envolve o `flutter_local_notifications`.
///
/// Notificações locais só são suportadas em Android, iOS e macOS; nas demais
/// plataformas (ex: Linux desktop) todos os métodos viram no-ops.
///
/// As chamadas ao plugin usam despacho dinâmico com tentativas, porque a
/// assinatura mudou entre versões (parâmetros posicionais -> nomeados).
class NotificationService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  Future<void> _chain = Future.value();

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'lembretes',
      'Lembretes e alertas',
      channelDescription: 'Vencimentos, limite de cartão e dívidas em grupos',
      importance: Importance.high,
      priority: Priority.high,
    ),
    iOS: DarwinNotificationDetails(),
    macOS: DarwinNotificationDetails(),
  );

  bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  /// Executa tarefas em fila, uma por vez (evita cancelar e agendar ao mesmo tempo).
  Future<void> enqueue(Future<void> Function() job) {
    _chain = _chain.then((_) => job()).catchError((_) {});
    return _chain;
  }

  Future<dynamic> _attempt(List<Future<dynamic> Function()> variants) async {
    Object? lastError;
    for (final variant in variants) {
      try {
        return await variant();
      } on NoSuchMethodError catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('Nenhuma variante de chamada disponível.');
  }

  Future<void> init() async {
    if (!isSupported || _initialized) return;

    tzdata.initializeTimeZones();
    try {
      final dynamic info = await FlutterTimezone.getLocalTimezone();
      final name = info is String ? info : info.identifier as String;
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: darwin,
      macOS: darwin,
    );

    final dynamic plugin = _plugin;
    await _attempt([
      () => plugin.initialize(settings: settings),
      () => plugin.initialize(settings),
    ]);
    _initialized = true;
  }

  /// Pede permissão de notificação ao usuário. `true` se concedida.
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    await init();

    if (Platform.isAndroid) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await android?.requestNotificationsPermission() ?? false;
    }
    if (Platform.isIOS) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      return await ios?.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          ) ??
          false;
    }
    final macos = _plugin
        .resolvePlatformSpecificImplementation<
          MacOSFlutterLocalNotificationsPlugin
        >();
    return await macos?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  /// Cancela os lembretes agendados (não remove alertas já exibidos).
  Future<void> cancelAllScheduled() async {
    if (!isSupported) return;
    await init();

    final dynamic plugin = _plugin;
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending) {
      final id = request.id;
      await _attempt([() => plugin.cancel(id: id), () => plugin.cancel(id)]);
    }
  }

  /// Substitui todos os lembretes agendados por [reminders].
  Future<void> scheduleAll(List<PlannedReminder> reminders) async {
    if (!isSupported) return;
    await init();
    await cancelAllScheduled();

    final dynamic plugin = _plugin;
    const mode = AndroidScheduleMode.inexactAllowWhileIdle;

    for (final reminder in reminders) {
      final when = tz.TZDateTime.from(reminder.when, tz.local);
      await _attempt([
        () => plugin.zonedSchedule(
          id: reminder.id,
          title: reminder.title,
          body: reminder.body,
          scheduledDate: when,
          notificationDetails: _details,
          androidScheduleMode: mode,
        ),
        () => plugin.zonedSchedule(
          reminder.id,
          reminder.title,
          reminder.body,
          when,
          _details,
          androidScheduleMode: mode,
        ),
      ]);
    }
  }

  /// Exibe uma notificação imediata.
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async {
    if (!isSupported) return;
    await init();

    final dynamic plugin = _plugin;
    await _attempt([
      () => plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: _details,
      ),
      () => plugin.show(id, title, body, _details),
    ]);
  }
}
