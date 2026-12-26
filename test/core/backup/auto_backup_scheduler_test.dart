import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/backup/auto_backup_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('AutoBackupSettings', () {
    test('desativado nunca fica pendente (isDue = false)', () {
      const settings = AutoBackupSettings(frequency: AutoBackupFrequency.off);
      expect(settings.isEnabled, isFalse);
      expect(settings.isDue(DateTime(2026, 12, 26, 12, 0)), isFalse);
      expect(settings.nextScheduledAt, isNull);
    });

    test('diário fica pendente quando nunca executou ou passou de 24h', () {
      const neverRan = AutoBackupSettings(frequency: AutoBackupFrequency.daily);
      expect(neverRan.isDue(DateTime(2026, 12, 26, 12, 0)), isTrue);

      final last = DateTime(2026, 12, 25, 10, 0);
      final recent = AutoBackupSettings(
        frequency: AutoBackupFrequency.daily,
        lastBackupAt: last,
      );
      expect(recent.isDue(DateTime(2026, 12, 26, 9, 59)), isFalse);
      expect(recent.isDue(DateTime(2026, 12, 26, 10, 0)), isTrue);
      expect(recent.nextScheduledAt, DateTime(2026, 12, 26, 10, 0));
    });

    test('semanal e mensal respeitam 7 e 30 dias', () {
      final last = DateTime(2026, 12, 1, 8, 0);
      final weekly = AutoBackupSettings(
        frequency: AutoBackupFrequency.weekly,
        lastBackupAt: last,
      );
      expect(weekly.isDue(DateTime(2026, 12, 7, 23, 59)), isFalse);
      expect(weekly.isDue(DateTime(2026, 12, 8, 8, 0)), isTrue);

      final monthly = AutoBackupSettings(
        frequency: AutoBackupFrequency.monthly,
        lastBackupAt: last,
      );
      expect(monthly.isDue(DateTime(2026, 12, 30, 8, 0)), isFalse);
      expect(monthly.isDue(DateTime(2026, 12, 31, 8, 0)), isTrue);
    });

    test('persiste e recarrega corretamente via SharedPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      final saved = AutoBackupSettings(
        frequency: AutoBackupFrequency.weekly,
        wifiOnly: false,
        lastBackupAt: DateTime(2026, 12, 25, 20, 30),
        lastStatus: 'success',
      );
      await writeAutoBackupSettings(prefs, saved);

      final loaded = readAutoBackupSettings(prefs);
      expect(loaded.frequency, AutoBackupFrequency.weekly);
      expect(loaded.wifiOnly, isFalse);
      expect(loaded.lastBackupAt, DateTime(2026, 12, 25, 20, 30));
      expect(loaded.lastStatus, 'success');
      expect(loaded.lastError, isNull);
    });
  });
}
