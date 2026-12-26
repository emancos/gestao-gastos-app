import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/security/group_vault_service.dart';
import '../../../core/security/personal_vault_service.dart';
import '../../../core/security/vault_firestore_codec.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/web_desktop_helpers.dart';

/// Portão obrigatório pós-login que garante que o Cofre Zero-Knowledge
/// esteja configurado e desbloqueado antes de exibir o [child] (`HomeScreen`).
///
/// - Se a conta já possui cofre e a DEK está no Keystore/Keychain local:
///   desbloqueia silenciosamente e libera o app sem fricção.
/// - Se a conta já possui cofre mas o dispositivo ainda não tem a chave:
///   exibe a tela "Desbloquear Cofre" (Google Drive, Senha ou Código de Recuperação).
/// - Se a conta ainda não possui cofre (nova ou legada):
///   exibe o assistente obrigatório de criação + migração automática dos dados já salvos.
class VaultGate extends ConsumerStatefulWidget {
  const VaultGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<VaultGate> createState() => _VaultGateState();
}

enum _VaultGateMode { loading, needsSetup, needsUnlock, unlocked }

class _VaultGateState extends ConsumerState<VaultGate> {
  final _localStore = VaultLocalKeyStore();
  final _driveKeyService = VaultDriveKeyService();
  final _migrationService = VaultMigrationService();
  final _groupVaultService = GroupVaultService();

  _VaultGateMode _mode = _VaultGateMode.loading;
  VaultMetadata _metadata = const VaultMetadata(enabled: false);
  String? _checkedUid;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      PersonalVaultSession.instance.lock();
      return;
    }

    if (PersonalVaultSession.instance.isUnlockedFor(user.uid)) {
      if (mounted) {
        setState(() {
          _checkedUid = user.uid;
          _mode = _VaultGateMode.unlocked;
        });
      }
      return;
    }

    setState(() {
      _mode = _VaultGateMode.loading;
      _errorMessage = null;
      _checkedUid = user.uid;
    });

    try {
      final userRef = FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid);
      DocumentSnapshot<Map<String, dynamic>> userSnap;
      try {
        // Prioriza o servidor para nunca ler um `vault` desatualizado do cache do navegador
        userSnap = await userRef.get(const GetOptions(source: Source.server));
      } catch (_) {
        userSnap = await userRef.get();
      }
      final vaultMeta = VaultMetadata.fromMap(
        (userSnap.data()?['vault'] as Map?)?.cast<String, dynamic>(),
      );

      if (!vaultMeta.enabled || vaultMeta.keyCheck == null) {
        if (!mounted) return;
        setState(() {
          _metadata = vaultMeta;
          _mode = _VaultGateMode.needsSetup;
        });
        return;
      }

      // Tenta desbloquear automaticamente com a chave salva no dispositivo
      final localDek = await _localStore.readDek(user.uid);
      if (localDek != null) {
        final ok = await PersonalVaultCrypto.verifyKeyCheck(
          vaultMeta.keyCheck!,
          localDek,
        );
        if (ok) {
          PersonalVaultSession.instance.unlock(user.uid, localDek);
          await _groupVaultService.loadAllUserGroupKeys(uid: user.uid);
          if (!mounted) return;
          setState(() {
            _metadata = vaultMeta;
            _mode = _VaultGateMode.unlocked;
          });
          return;
        }
      }

      if (!mounted) return;
      setState(() {
        _metadata = vaultMeta;
        _mode = _VaultGateMode.needsUnlock;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Não foi possível verificar o cofre de criptografia: $e';
        _mode = _VaultGateMode.needsUnlock;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentUid != null && currentUid != _checkedUid) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
    }

    return switch (_mode) {
      _VaultGateMode.unlocked => widget.child,
      _VaultGateMode.loading => const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: 14),
              Text('Verificando cofre de criptografia...'),
            ],
          ),
        ),
      ),
      _VaultGateMode.needsSetup => _VaultSetupScreen(
        localStore: _localStore,
        driveKeyService: _driveKeyService,
        migrationService: _migrationService,
        onCompleted: () {
          if (mounted) {
            setState(() => _mode = _VaultGateMode.unlocked);
          }
        },
      ),
      _VaultGateMode.needsUnlock => _VaultUnlockScreen(
        metadata: _metadata,
        initialError: _errorMessage,
        localStore: _localStore,
        driveKeyService: _driveKeyService,
        onUnlocked: () {
          if (mounted) {
            setState(() => _mode = _VaultGateMode.unlocked);
          }
        },
        onRetryBootstrap: _bootstrap,
      ),
    };
  }
}

// ---------------------------------------------------------------------------
// Tela 1: Assistente obrigatório de configuração + migração inicial
// ---------------------------------------------------------------------------

class _VaultSetupScreen extends StatefulWidget {
  const _VaultSetupScreen({
    required this.localStore,
    required this.driveKeyService,
    required this.migrationService,
    required this.onCompleted,
  });

  final VaultLocalKeyStore localStore;
  final VaultDriveKeyService driveKeyService;
  final VaultMigrationService migrationService;
  final VoidCallback onCompleted;

  @override
  State<_VaultSetupScreen> createState() => _VaultSetupScreenState();
}

class _VaultSetupScreenState extends State<_VaultSetupScreen> {
  bool _useDrive = true;
  bool _usePassword = true;
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _obscure = true;

  bool _isBusy = false;
  String _progressStage = '';
  double? _progressValue;
  String? _error;

  // Após ativar e migrar, exibe o código de recuperação antes de liberar o app
  String? _recoveryCode;
  VaultMigrationReport? _migrationReport;
  bool _copiedRecovery = false;

  @override
  void dispose() {
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _activateVault() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    if (!_useDrive && !_usePassword) {
      setState(
        () => _error =
            'Selecione pelo menos um modo (Google Drive e/ou Senha do Cofre).',
      );
      return;
    }

    if (_usePassword) {
      final p1 = _passwordController.text.trim();
      final p2 = _confirmController.text.trim();
      if (p1.length < 6) {
        setState(
          () => _error = 'A senha do cofre deve ter pelo menos 6 caracteres.',
        );
        return;
      }
      if (p1 != p2) {
        setState(() => _error = 'As senhas informadas não coincidem.');
        return;
      }
    }

    setState(() {
      _isBusy = true;
      _error = null;
      _progressStage = 'Gerando chave AES-256...';
      _progressValue = null;
    });

    try {
      Uint8List? existingDriveDek;
      if (_useDrive) {
        setState(
          () => _progressStage =
              'Verificando se já existe chave no seu Google Drive...',
        );
        try {
          existingDriveDek = await widget.driveKeyService.fetchDekFromDrive(
            uid: user.uid,
          );
        } catch (_) {
          // Segue para gerar/salvar se ainda não houver arquivo no Drive
        }
      }

      final dek = existingDriveDek ?? PersonalVaultCrypto.generateDek();
      final keyCheck = await PersonalVaultCrypto.createKeyCheck(dek);

      Map<String, dynamic>? wrappedDek;
      if (_usePassword) {
        setState(() => _progressStage = 'Protegendo chave com sua senha...');
        wrappedDek = await PersonalVaultCrypto.wrapDekWithPassword(
          dek: dek,
          password: _passwordController.text.trim(),
        );
      }

      if (_useDrive && existingDriveDek == null) {
        setState(
          () => _progressStage =
              'Salvando chave no seu Google Drive privado...',
        );
        await widget.driveKeyService.saveDekToDrive(uid: user.uid, dek: dek);
      }

      // Grava metadados públicos do cofre no documento do usuário
      setState(() => _progressStage = 'Ativando cofre na conta...');
      final vaultMeta = VaultMetadata(
        enabled: true,
        keyCheck: keyCheck,
        wrappedDek: wrappedDek,
        hasDriveBackup: _useDrive,
      );
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'vault': vaultMeta.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Salva localmente e ativa na sessão
      await widget.localStore.saveDek(user.uid, dek);
      PersonalVaultSession.instance.unlock(user.uid, dek);
      await GroupVaultService().loadAllUserGroupKeys(uid: user.uid);

      // Migra dados pessoais já salvos em lotes idempotentes
      final report = await widget.migrationService.migrateUserPersonalData(
        uid: user.uid,
        dek: dek,
        onProgress: (done, total, stage) {
          if (!mounted) return;
          setState(() {
            _progressStage = stage;
            _progressValue = total > 0 ? done / total : 1.0;
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _recoveryCode = PersonalVaultCrypto.formatRecoveryCode(dek);
        _migrationReport = report;
      });
    } on VaultException catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _error = 'Erro ao ativar criptografia: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Criptografia Zero-Knowledge'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton.icon(
            onPressed: _isBusy
                ? null
                : () async {
                    PersonalVaultSession.instance.lock();
                    await FirebaseAuth.instance.signOut();
                  },
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sair'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            children: [
              // Hero
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGradient(theme.brightness),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(
                          Icons.verified_user_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Seus dados financeiros só você lê',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Todas as suas despesas pessoais, fixos, cartões, salário e novos comprovantes são criptografados no dispositivo (AES-256-GCM) antes de ir para a nuvem.',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Etapa pós-ativação: mostrar código de recuperação
              if (_recoveryCode != null) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.check_circle_rounded,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Cofre ativado com sucesso!',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_migrationReport != null &&
                            _migrationReport!.totalDocsMigrated > 0) ...[
                          const SizedBox(height: 8),
                          Text(
                            '${_migrationReport!.totalDocsMigrated} registro(s) já salvos foram criptografados automaticamente.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Text(
                          'Guarde seu Código de Recuperação em local seguro:',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: SelectableText(
                            _recoveryCode!,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: _recoveryCode!),
                            );
                            if (!context.mounted) return;
                            setState(() => _copiedRecovery = true);
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Código de recuperação copiado!',
                                ),
                              ),
                            );
                          },
                          icon: Icon(
                            _copiedRecovery
                                ? Icons.check_rounded
                                : Icons.copy_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _copiedRecovery
                                ? 'Código copiado'
                                : 'Copiar código de recuperação',
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: widget.onCompleted,
                          icon: const Icon(Icons.arrow_forward_rounded),
                          label: const Text('Continuar para o ContaCerta'),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                // Seleção dos modos de proteção da chave
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        CheckboxListTile(
                          value: _useDrive,
                          onChanged: _isBusy
                              ? null
                              : (v) => setState(() => _useDrive = v ?? false),
                          title: const Text(
                            'Salvar chave no meu Google Drive privado',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: const Text(
                            'Desbloqueia automaticamente na Web e em novos celulares sem depender do Firebase.',
                          ),
                        ),
                        const Divider(height: 1),
                        CheckboxListTile(
                          value: _usePassword,
                          onChanged: _isBusy
                              ? null
                              : (v) =>
                                    setState(() => _usePassword = v ?? false),
                          title: const Text(
                            'Proteger com Senha do Cofre',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                          subtitle: const Text(
                            'Permite desbloquear com sua senha mesmo sem acesso ao Google Drive.',
                          ),
                        ),
                        if (_usePassword)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                            child: Column(
                              children: [
                                TextField(
                                  controller: _passwordController,
                                  obscureText: _obscure,
                                  enabled: !_isBusy,
                                  decoration: InputDecoration(
                                    labelText: 'Senha do Cofre (mín. 6 dígitos)',
                                    suffixIcon: IconButton(
                                      icon: Icon(
                                        _obscure
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined,
                                      ),
                                      onPressed: () =>
                                          setState(() => _obscure = !_obscure),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                TextField(
                                  controller: _confirmController,
                                  obscureText: _obscure,
                                  enabled: !_isBusy,
                                  decoration: const InputDecoration(
                                    labelText: 'Confirmar Senha do Cofre',
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                if (_error != null) ...[
                  Card(
                    color: theme.colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: theme.colorScheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                if (_isBusy) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _progressStage,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 10),
                          LinearProgressIndicator(value: _progressValue),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                FilledButton.icon(
                  onPressed: _isBusy ? null : _activateVault,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.lock_rounded),
                  label: const Text(
                    'Ativar e criptografar meus dados',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Tela 2: Desbloquear Cofre em um novo dispositivo / Web
// ---------------------------------------------------------------------------

class _VaultUnlockScreen extends StatefulWidget {
  const _VaultUnlockScreen({
    required this.metadata,
    required this.localStore,
    required this.driveKeyService,
    required this.onUnlocked,
    required this.onRetryBootstrap,
    this.initialError,
  });

  final VaultMetadata metadata;
  final VaultLocalKeyStore localStore;
  final VaultDriveKeyService driveKeyService;
  final VoidCallback onUnlocked;
  final VoidCallback onRetryBootstrap;
  final String? initialError;

  @override
  State<_VaultUnlockScreen> createState() => _VaultUnlockScreenState();
}

class _VaultUnlockScreenState extends State<_VaultUnlockScreen> {
  final _passwordController = TextEditingController();
  final _recoveryController = TextEditingController();
  bool _obscure = true;
  bool _showRecoveryInput = false;
  bool _isBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.initialError;
  }

  @override
  void dispose() {
    _passwordController.dispose();
    _recoveryController.dispose();
    super.dispose();
  }

  Future<void> _finishUnlock(Uint8List dek) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    if (widget.metadata.keyCheck != null) {
      final valid = await PersonalVaultCrypto.verifyKeyCheck(
        widget.metadata.keyCheck!,
        dek,
      );
      if (!valid) {
        throw const VaultException(
          'A chave fornecida não corresponde a esta conta.',
        );
      }
    }

    await widget.localStore.saveDek(user.uid, dek);
    PersonalVaultSession.instance.unlock(user.uid, dek);
    await GroupVaultService().loadAllUserGroupKeys(uid: user.uid);
    widget.onUnlocked();
  }

  Future<void> _unlockWithDrive() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      final dek = await widget.driveKeyService.fetchDekFromDrive(uid: user.uid);
      if (dek == null) {
        throw const VaultException(
          'Nenhuma chave encontrada neste Google Drive. Use sua Senha do Cofre ou Código de Recuperação.',
        );
      }
      await _finishUnlock(dek);
    } on VaultException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Erro ao acessar Google Drive: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _unlockWithPassword() async {
    final wrapped = widget.metadata.wrappedDek;
    if (wrapped == null) return;
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      final dek = await PersonalVaultCrypto.unwrapDekWithPassword(
        wrapped: wrapped,
        password: _passwordController.text,
      );
      await _finishUnlock(dek);
    } on VaultException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Falha ao validar senha: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _unlockWithRecoveryCode() async {
    setState(() {
      _isBusy = true;
      _error = null;
    });
    try {
      final dek = PersonalVaultCrypto.parseRecoveryCode(
        _recoveryController.text,
      );
      await _finishUnlock(dek);
    } on VaultException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Código inválido: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Desbloquear Cofre'),
        automaticallyImplyLeading: false,
        actions: [
          TextButton.icon(
            onPressed: _isBusy
                ? null
                : () async {
                    PersonalVaultSession.instance.lock();
                    await FirebaseAuth.instance.signOut();
                  },
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('Sair'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
            children: [
              Icon(
                Icons.lock_outline_rounded,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                'Seus dados estão criptografados',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Desbloqueie o cofre neste dispositivo para visualizar suas despesas pessoais.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),

              if (_error != null) ...[
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              if (widget.metadata.hasDriveBackup) ...[
                FilledButton.icon(
                  onPressed: _isBusy ? null : _unlockWithDrive,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.cloud_done_outlined),
                  label: const Text(
                    'Desbloquear com Google Drive',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 14),
              ],

              if (widget.metadata.hasPassword) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _passwordController,
                          obscureText: _obscure,
                          enabled: !_isBusy,
                          onSubmitted: (_) => _unlockWithPassword(),
                          decoration: InputDecoration(
                            labelText: 'Senha do Cofre',
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscure
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: _isBusy ? null : _unlockWithPassword,
                          icon: const Icon(Icons.key_rounded),
                          label: const Text('Desbloquear com senha'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],

              TextButton(
                onPressed: _isBusy
                    ? null
                    : () => setState(
                        () => _showRecoveryInput = !_showRecoveryInput,
                      ),
                child: Text(
                  _showRecoveryInput
                      ? 'Ocultar Código de Recuperação'
                      : 'Usar Código de Recuperação',
                ),
              ),

              if (_showRecoveryInput)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _recoveryController,
                          enabled: !_isBusy,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Código de Recuperação (64 hex)',
                            hintText: 'A1B2-C3D4-...',
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _isBusy ? null : _unlockWithRecoveryCode,
                          icon: const Icon(Icons.vpn_key_outlined),
                          label: const Text('Desbloquear com código'),
                        ),
                      ],
                    ),
                  ),
                ),

              if (_isBusy) ...[
                const SizedBox(height: 16),
                const Center(child: CircularProgressIndicator()),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Tela de gerenciamento do Cofre em Configurações (copiar código de recuperação,
/// salvar chave no Google Drive ou verificar migração de registros pendentes).
class VaultSettingsScreen extends StatefulWidget {
  const VaultSettingsScreen({super.key});

  @override
  State<VaultSettingsScreen> createState() => _VaultSettingsScreenState();
}

class _VaultSettingsScreenState extends State<VaultSettingsScreen> {
  final _localStore = VaultLocalKeyStore();
  final _driveKeyService = VaultDriveKeyService();
  final _migrationService = VaultMigrationService();
  final _importCodeController = TextEditingController();

  bool _isBusy = false;
  bool _showCode = false;
  String? _statusMessage;

  @override
  void dispose() {
    _importCodeController.dispose();
    super.dispose();
  }

  Future<void> _applyRecoveryCode() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      final dek = PersonalVaultCrypto.parseRecoveryCode(
        _importCodeController.text,
      );
      final keyCheck = await PersonalVaultCrypto.createKeyCheck(dek);

      await _localStore.saveDek(user.uid, dek);
      PersonalVaultSession.instance.unlock(user.uid, dek);
      await GroupVaultService().loadAllUserGroupKeys(uid: user.uid);

      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'vault': {'enabled': true, 'keyCheck': keyCheck},
      }, SetOptions(merge: true));

      try {
        await _driveKeyService.saveDekToDrive(uid: user.uid, dek: dek);
      } catch (_) {
        // Drive opcional caso o usuário não autorize agora
      }

      _importCodeController.clear();
      if (!mounted) return;
      setState(
        () => _statusMessage =
            'Chave restaurada com sucesso! Volte ao Resumo para carregar seus dados.',
      );
    } on VaultException catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Erro ao aplicar código: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _backupKeyToDrive() async {
    final user = FirebaseAuth.instance.currentUser;
    final dek = user != null ? PersonalVaultSession.instance.dekFor(user.uid) : null;
    if (user == null || dek == null) return;

    setState(() {
      _isBusy = true;
      _statusMessage = null;
    });
    try {
      await _driveKeyService.saveDekToDrive(uid: user.uid, dek: dek);
      await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
        'vault': {'hasDriveBackup': true},
      }, SetOptions(merge: true));
      if (!mounted) return;
      setState(
        () => _statusMessage =
            'Chave salva no seu Google Drive privado com sucesso!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Erro ao salvar no Google Drive: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _runMigrationCheck() async {
    final user = FirebaseAuth.instance.currentUser;
    final dek = user != null ? PersonalVaultSession.instance.dekFor(user.uid) : null;
    if (user == null || dek == null) return;

    setState(() {
      _isBusy = true;
      _statusMessage = 'Verificando registros legados...';
    });
    try {
      final report = await _migrationService.migrateUserPersonalData(
        uid: user.uid,
        dek: dek,
      );
      if (!mounted) return;
      setState(
        () => _statusMessage = report.totalDocsMigrated == 0
            ? 'Todos os seus registros pessoais já estão 100% criptografados!'
            : '${report.totalDocsMigrated} registro(s) adicional(is) criptografado(s)!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _statusMessage = 'Erro na verificação: $e');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = FirebaseAuth.instance.currentUser;
    final dek = user != null ? PersonalVaultSession.instance.dekFor(user.uid) : null;
    final recoveryCode = dek != null
        ? PersonalVaultCrypto.formatRecoveryCode(dek)
        : null;

    return Scaffold(
      appBar: isWebDesktopLayout(context)
          ? null
          : AppBar(title: const Text('Criptografia Zero-Knowledge')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_user_rounded,
                        color: theme.colorScheme.primary,
                        size: 30,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              dek != null
                                  ? 'Cofre ativo e desbloqueado (AES-256-GCM)'
                                  : 'Cofre bloqueado',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Despesas pessoais, fixos, entradas extras, cartões, salário e novos comprovantes são cifrados no seu dispositivo.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              if (recoveryCode != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Código de Recuperação',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        if (_showCode)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: SelectableText(
                              recoveryCode,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () =>
                                    setState(() => _showCode = !_showCode),
                                icon: Icon(
                                  _showCode
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  size: 18,
                                ),
                                label: Text(_showCode ? 'Ocultar' : 'Revelar'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: recoveryCode),
                                  );
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Código de recuperação copiado!',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.copy_rounded, size: 18),
                                label: const Text('Copiar'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),

              FilledButton.icon(
                onPressed: _isBusy ? null : _backupKeyToDrive,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: const Text('Salvar/Atualizar chave no Google Drive'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isBusy ? null : _runMigrationCheck,
                icon: const Icon(Icons.sync_lock_rounded),
                label: const Text('Verificar e criptografar registros legados'),
              ),
              const SizedBox(height: 16),

              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Importar chave de outro dispositivo',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Se seus dados antigos foram criptografados em outro dispositivo, cole aqui o Código de Recuperação original para restaurar o acesso.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _importCodeController,
                        enabled: !_isBusy,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Código de Recuperação (64 hex)',
                          hintText: 'A1B2-C3D4-...',
                        ),
                      ),
                      const SizedBox(height: 10),
                      FilledButton.tonalIcon(
                        onPressed: _isBusy ? null : _applyRecoveryCode,
                        icon: const Icon(Icons.vpn_key_outlined, size: 18),
                        label: const Text('Aplicar Código de Recuperação'),
                      ),
                    ],
                  ),
                ),
              ),

              if (_statusMessage != null) ...[
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      _statusMessage!,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
