import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/config/app_info.dart';
import '../../account/data/account_repository.dart';
import '../../account/presentation/account_providers.dart';
import 'settings_section_header.dart';

/// Seção "Conta e dados" das Configurações: exportar, trocar senha/e-mail e
/// excluir a conta.
class AccountSettingsSection extends ConsumerWidget {
  const AccountSettingsSection({super.key});

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('Gerando arquivos...')),
    );

    try {
      if (kIsWeb) {
        final files = await ref
            .read(accountRepositoryProvider)
            .exportCsvContents();
        messenger.hideCurrentSnackBar();
        await SharePlus.instance.share(
          ShareParams(
            files: [
              for (final entry in files.entries)
                XFile.fromData(
                  utf8.encode(entry.value),
                  name: entry.key,
                  mimeType: 'text/csv',
                ),
            ],
            subject: 'Exportação - ${AppInfo.name}',
          ),
        );
        return;
      }

      final paths = await ref.read(accountRepositoryProvider).exportData();
      messenger.hideCurrentSnackBar();

      final canShare =
          Platform.isAndroid ||
          Platform.isIOS ||
          Platform.isMacOS ||
          Platform.isWindows;

      if (canShare) {
        await SharePlus.instance.share(
          ShareParams(
            files: [for (final path in paths) XFile(path)],
            subject: 'Exportação - ${AppInfo.name}',
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Arquivos salvos em ${File(paths.first).parent.path}',
            ),
          ),
        );
      }
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(content: Text('Não foi possível exportar: $e')),
      );
    }
  }

  Future<void> _openDialog(
    BuildContext context,
    Widget dialog,
    String successMessage,
  ) async {
    final done = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => dialog,
    );
    if (done == true && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(successMessage)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(accountRepositoryProvider);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsSectionHeader('Conta e dados'),
        if (repo.email != null)
          ListTile(
            leading: const Icon(Icons.alternate_email_rounded),
            title: const Text('Conta conectada'),
            subtitle: Text(repo.email!),
          ),
        ListTile(
          leading: const Icon(Icons.verified_user_outlined),
          title: const Text('Criptografia Zero-Knowledge'),
          subtitle: const Text(
            'Código de recuperação, chave no Google Drive e status do cofre.',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/vault-settings'),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_sync_outlined),
          title: const Text('Backup no Google Drive'),
          subtitle: const Text(
            'Salvar e restaurar suas despesas pessoais no seu Google Drive.',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/google-drive-backup'),
        ),
        ListTile(
          leading: const Icon(Icons.file_download_outlined),
          title: const Text('Exportar meus dados (CSV)'),
          subtitle: const Text(
            'Despesas, gastos fixos e entradas extras, para abrir no Excel '
            'ou Planilhas.',
          ),
          onTap: () => _export(context, ref),
        ),
        if (repo.hasPasswordProvider) ...[
          ListTile(
            leading: const Icon(Icons.password_rounded),
            title: const Text('Alterar senha'),
            onTap: () => _openDialog(
              context,
              const _ChangePasswordDialog(),
              'Senha alterada com sucesso.',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.mark_email_read_outlined),
            title: const Text('Alterar e-mail'),
            onTap: () => _openDialog(
              context,
              const _ChangeEmailDialog(),
              'Enviamos um link de confirmação para o novo e-mail.',
            ),
          ),
        ],
        ListTile(
          leading: Icon(
            Icons.delete_forever_outlined,
            color: theme.colorScheme.error,
          ),
          title: Text(
            'Excluir conta',
            style: TextStyle(color: theme.colorScheme.error),
          ),
          subtitle: const Text('Apaga a conta e todos os seus dados.'),
          onTap: () => showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => const _DeleteAccountDialog(),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Alterar senha
// ---------------------------------------------------------------
class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(accountRepositoryProvider)
          .changePassword(
            currentPassword: _current.text,
            newPassword: _new.text,
          );
      if (mounted) Navigator.pop(context, true);
    } on AccountException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Alterar senha'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _current,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha atual'),
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Informe a senha atual.' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _new,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Nova senha'),
                validator: (v) => (v == null || v.length < 6)
                    ? 'Use pelo menos 6 caracteres.'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirm,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirmar nova senha',
                ),
                validator: (v) =>
                    v != _new.text ? 'As senhas não conferem.' : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Alterar'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Alterar e-mail
// ---------------------------------------------------------------
class _ChangeEmailDialog extends ConsumerStatefulWidget {
  const _ChangeEmailDialog();

  @override
  ConsumerState<_ChangeEmailDialog> createState() => _ChangeEmailDialogState();
}

class _ChangeEmailDialogState extends ConsumerState<_ChangeEmailDialog> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(accountRepositoryProvider)
          .requestEmailChange(
            currentPassword: _password.text,
            newEmail: _email.text,
          );
      if (mounted) Navigator.pop(context, true);
    } on AccountException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Alterar e-mail'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Enviaremos um link de confirmação ao novo endereço. O e-mail '
                'só muda depois que você confirmar pelo link.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Novo e-mail'),
                validator: (v) {
                  final value = v?.trim() ?? '';
                  return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)
                      ? null
                      : 'Informe um e-mail válido.';
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Senha atual'),
                validator: (v) =>
                    (v == null || v.isEmpty) ? 'Informe a senha atual.' : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Enviar link'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Excluir conta
// ---------------------------------------------------------------
class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() =>
      _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  static const String _confirmWord = 'EXCLUIR';

  final _confirm = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _confirm.dispose();
    _password.dispose();
    super.dispose();
  }

  bool get _confirmed => _confirm.text.trim().toUpperCase() == _confirmWord;

  Future<void> _delete() async {
    final repo = ref.read(accountRepositoryProvider);
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      if (repo.hasPasswordProvider) {
        if (_password.text.isEmpty) {
          throw const AccountException('Informe sua senha para confirmar.');
        }
        await repo.reauthenticateWithPassword(_password.text);
      } else {
        await repo.reauthenticateWithGoogle();
      }

      await repo.deleteAccountAndData();
      if (mounted) Navigator.pop(context, true);
    } on AccountException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Não foi possível excluir a conta: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final usesPassword = ref
        .read(accountRepositoryProvider)
        .hasPasswordProvider;

    return AlertDialog(
      title: const Text('Excluir conta'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Isto apaga permanentemente suas despesas, gastos fixos, '
              'entradas extras, formas de pagamento e recibos, e não pode '
              'ser desfeito.',
            ),
            const SizedBox(height: 8),
            Text(
              'Grupos criados só por você também são apagados. Em grupos de '
              'outras pessoas, seu nome e as despesas que você lançou '
              'permanecem para os demais membros. Se você criou um grupo com '
              'outros membros, exclua-o antes.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _confirm,
              enabled: !_busy,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Digite EXCLUIR para confirmar',
              ),
            ),
            if (usesPassword) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                enabled: !_busy,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Sua senha'),
              ),
            ] else ...[
              const SizedBox(height: 12),
              Text(
                'Você vai confirmar com a sua conta Google.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            if (_busy) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
              const SizedBox(height: 4),
              Text('Apagando dados...', style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: (_busy || !_confirmed) ? null : _delete,
          child: const Text('Excluir definitivamente'),
        ),
      ],
    );
  }
}
