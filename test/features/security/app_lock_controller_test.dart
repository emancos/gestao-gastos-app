import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/security/app_lock_service.dart';
import 'package:gestao_contas_app/features/security/presentation/app_lock_providers.dart';
import 'package:gestao_contas_app/features/settings/presentation/local_settings_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeLockService implements AppLockService {
  _FakeLockService({required this.result});

  bool result;
  int calls = 0;

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<bool> authenticate({required String reason}) async {
    calls++;
    return result;
  }
}

Future<ProviderContainer> _container({
  required bool lockEnabled,
  required _FakeLockService service,
}) async {
  SharedPreferences.setMockInitialValues({
    'settings.app_lock_enabled': lockEnabled,
  });
  final prefs = await SharedPreferences.getInstance();

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      appLockServiceProvider.overrideWithValue(service),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('AppLockController', () {
    test('começa bloqueado só se a preferência estiver ligada', () async {
      final on = await _container(
        lockEnabled: true,
        service: _FakeLockService(result: true),
      );
      expect(on.read(appLockControllerProvider), isTrue);

      final off = await _container(
        lockEnabled: false,
        service: _FakeLockService(result: true),
      );
      expect(off.read(appLockControllerProvider), isFalse);
    });

    test(
      'unlock com sucesso libera o app; com falha mantém bloqueado',
      () async {
        final service = _FakeLockService(result: false);
        final container = await _container(lockEnabled: true, service: service);
        final controller = container.read(appLockControllerProvider.notifier);

        expect(await controller.unlock(), isFalse);
        expect(container.read(appLockControllerProvider), isTrue);

        service.result = true;
        expect(await controller.unlock(), isTrue);
        expect(container.read(appLockControllerProvider), isFalse);
      },
    );

    test('verify confirma identidade sem mudar o estado de bloqueio', () async {
      final service = _FakeLockService(result: true);
      final container = await _container(lockEnabled: true, service: service);

      expect(
        await container.read(appLockControllerProvider.notifier).verify('x'),
        isTrue,
      );
      expect(container.read(appLockControllerProvider), isTrue);
      expect(service.calls, 1);
    });

    test('voltar rápido do segundo plano não bloqueia', () async {
      final container = await _container(
        lockEnabled: true,
        service: _FakeLockService(result: true),
      );
      final controller = container.read(appLockControllerProvider.notifier);
      await controller.unlock();

      controller
        ..onBackgrounded()
        ..onResumed();

      expect(container.read(appLockControllerProvider), isFalse);
    });

    test('release remove o bloqueio sem autenticar', () async {
      final service = _FakeLockService(result: false);
      final container = await _container(lockEnabled: true, service: service);

      container.read(appLockControllerProvider.notifier).release();

      expect(container.read(appLockControllerProvider), isFalse);
      expect(service.calls, 0);
    });
  });
}
