import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/auto_backup_scheduler.dart';
import '../../../core/backup/google_drive_backup_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/web_desktop_helpers.dart';

final googleDriveBackupServiceProvider = Provider<GoogleDriveBackupService>((
  ref,
) {
  return GoogleDriveBackupService();
});

/// Tela de Backup e Restauração no Google Drive (estilo WhatsApp),
/// armazenando os dados pessoais na pasta privada `appDataFolder`.
class GoogleDriveBackupScreen extends ConsumerStatefulWidget {
  const GoogleDriveBackupScreen({super.key});

  @override
  ConsumerState<GoogleDriveBackupScreen> createState() =>
      _GoogleDriveBackupScreenState();
}

class _GoogleDriveBackupScreenState
    extends ConsumerState<GoogleDriveBackupScreen> {
  DriveBackupMetadata? _metadata;
  bool _isBusy = false;
  String? _busyMessage;
  String? _errorMessage;
  bool _checkedOnce = false;

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Future<void> _checkBackup() async {
    setState(() {
      _isBusy = true;
      _busyMessage = 'Verificando backup no Google Drive...';
      _errorMessage = null;
    });

    try {
      final meta = await ref
          .read(googleDriveBackupServiceProvider)
          .checkLatestBackup();
      if (!mounted) return;
      setState(() {
        _metadata = meta;
        _checkedOnce = true;
      });
    } on DriveBackupException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Erro inesperado: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyMessage = null;
        });
      }
    }
  }

  Future<void> _runBackup() async {
    setState(() {
      _isBusy = true;
      _busyMessage = 'Enviando backup para o Google Drive...';
      _errorMessage = null;
    });

    try {
      final meta = await ref
          .read(googleDriveBackupServiceProvider)
          .createBackup();
      await ref
          .read(autoBackupSettingsProvider.notifier)
          .recordManualBackupSuccess(meta.modifiedTime);
      if (!mounted) return;
      setState(() {
        _metadata = meta;
        _checkedOnce = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Backup concluído! ${meta.expensesCount ?? 0} despesas salvas no Google Drive.',
          ),
        ),
      );
    } on DriveBackupException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Erro ao fazer backup: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyMessage = null;
        });
      }
    }
  }

  Future<void> _runRestore() async {
    final mode = await showDialog<BackupRestoreMode>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.restore_rounded, size: 28),
        title: const Text('Restaurar backup do Google Drive'),
        content: const Text(
          'Como deseja restaurar suas despesas pessoais?\n\n'
          '• Mesclar (recomendado): restaura os dados do backup sem apagar lançamentos mais recentes.\n'
          '• Substituir tudo: apaga as despesas pessoais atuais e restaura exatamente o backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, BackupRestoreMode.replace),
            child: const Text('Substituir tudo'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, BackupRestoreMode.merge),
            child: const Text('Mesclar'),
          ),
        ],
      ),
    );

    if (mode == null || !mounted) return;

    setState(() {
      _isBusy = true;
      _busyMessage = 'Baixando e restaurando dados...';
      _errorMessage = null;
    });

    try {
      final result = await ref
          .read(googleDriveBackupServiceProvider)
          .restoreBackup(mode: mode);
      if (!mounted) return;
      final dateStr = DateFormat('dd/MM/yyyy HH:mm').format(result.backupDate);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Backup de $dateStr restaurado: '
            '${result.expensesCount} despesas, '
            '${result.fixedExpensesCount} fixos e '
            '${result.paymentMethodsCount} formas de pagamento.',
          ),
        ),
      );
    } on DriveBackupException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = 'Erro ao restaurar backup: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
          _busyMessage = null;
        });
      }
    }
  }

  Future<void> _pickFrequency(AutoBackupFrequency current) async {
    final selected = await showDialog<AutoBackupFrequency>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Backup automático no Google Drive'),
        children: [
          for (final freq in AutoBackupFrequency.values)
            ListTile(
              leading: Icon(
                freq == current
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                color: freq == current
                    ? Theme.of(dialogContext).colorScheme.primary
                    : null,
              ),
              title: Text(freq.label),
              onTap: () => Navigator.pop(dialogContext, freq),
            ),
        ],
      ),
    );
    if (selected == null || selected == current || !mounted) return;

    await ref
        .read(autoBackupSettingsProvider.notifier)
        .setFrequency(selected);

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          selected == AutoBackupFrequency.off
              ? 'Backup automático desativado.'
              : 'Backup automático agendado: ${selected.label}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateFmt = DateFormat("dd/MM/yyyy 'às' HH:mm");
    final autoSettings = ref.watch(autoBackupSettingsProvider);
    final effectiveLastBackup = _metadata?.modifiedTime ?? autoSettings.lastBackupAt;

    return Scaffold(
      appBar: isWebDesktopLayout(context)
          ? null
          : AppBar(title: const Text('Backup no Google Drive')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              // ── Hero Card (estilo WhatsApp) ──
              Container(
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGradient(theme.brightness),
                  borderRadius: BorderRadius.circular(24),
                ),
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.cloud_done_outlined,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Último backup no Google Drive',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                effectiveLastBackup != null
                                    ? dateFmt.format(effectiveLastBackup)
                                    : (_checkedOnce
                                          ? 'Nenhum backup encontrado ainda'
                                          : 'Toque em verificar ou fazer backup'),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.88),
                                  fontSize: 12.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_metadata != null) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        children: [
                          _HeroChip(
                            label: 'Tamanho: ${_formatSize(_metadata!.sizeBytes)}',
                          ),
                          if (_metadata!.googleEmail != null)
                            _HeroChip(label: _metadata!.googleEmail!),
                          if (_metadata!.expensesCount != null)
                            _HeroChip(
                              label: '${_metadata!.expensesCount} despesas',
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (_isBusy) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _busyMessage ?? 'Processando...',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (_errorMessage != null) ...[
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          color: theme.colorScheme.onErrorContainer,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onErrorContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              // ── Ações principais ──
              FilledButton.icon(
                onPressed: _isBusy ? null : _runBackup,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const Text(
                  'Fazer backup agora',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _checkBackup,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Verificar'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _isBusy ? null : _runRestore,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      icon: const Icon(Icons.cloud_download_outlined, size: 18),
                      label: const Text('Restaurar'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ── Backup automático agendado (estilo WhatsApp) ──
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                        child: Row(
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 18,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Backup automático agendado',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (kIsWeb)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                          child: Text(
                            'O serviço agendado em segundo plano funciona no aplicativo Android. '
                            'Na versão Web, use o botão "Fazer backup agora" sempre que quiser salvar.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      else ...[
                        ListTile(
                          leading: const Icon(Icons.event_repeat_rounded),
                          title: const Text('Frequência do backup'),
                          subtitle: Text(autoSettings.frequency.label),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _isBusy
                              ? null
                              : () => _pickFrequency(autoSettings.frequency),
                        ),
                        SwitchListTile(
                          secondary: const Icon(Icons.wifi_rounded),
                          title: const Text('Fazer backup apenas no Wi-Fi'),
                          subtitle: const Text(
                            'Evita consumo de dados móveis no serviço em segundo plano.',
                          ),
                          value: autoSettings.wifiOnly,
                          onChanged: autoSettings.isEnabled
                              ? (val) => ref
                                    .read(autoBackupSettingsProvider.notifier)
                                    .setWifiOnly(val)
                              : null,
                        ),
                        if (autoSettings.isEnabled) ...[
                          const Divider(height: 8),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (autoSettings.nextScheduledAt != null)
                                  Text(
                                    'Próximo backup previsto: '
                                    '${dateFmt.format(autoSettings.nextScheduledAt!)}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                if (autoSettings.lastStatus ==
                                    'needs_reauth') ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Atenção: o serviço automático precisa que você toque em '
                                    '"Fazer backup agora" uma vez para renovar a permissão do Google Drive.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.error,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // ── O que é incluído no backup ──
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'O que é salvo no backup',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const _BulletItem(
                        'Todas as suas despesas pessoais e parcelas',
                      ),
                      const _BulletItem('Gastos fixos mensais e entradas extras'),
                      const _BulletItem(
                        'Formas de pagamento pessoais (cartões, Pix, etc.)',
                      ),
                      const _BulletItem(
                        'Histórico de quitação mensal, salário e configurações',
                      ),
                      const Divider(height: 22),
                      Text(
                        'Privacidade: o arquivo é armazenado na pasta oculta de aplicativos '
                        '(appDataFolder) do seu próprio Google Drive, invisível nas pastas '
                        'comuns e acessível somente pelo ContaCerta.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _BulletItem extends StatelessWidget {
  const _BulletItem(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.check_circle_outline_rounded,
            size: 16,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}
