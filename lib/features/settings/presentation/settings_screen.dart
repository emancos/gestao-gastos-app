import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/storage/receipt_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/financial_period.dart';
import '../../../core/utils/split_calculator.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/presentation/expense_category_ui.dart';
import '../../expenses/presentation/location_picker_sheet.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';
import '../../notifications/presentation/notification_providers.dart';
import '../../security/presentation/app_lock_providers.dart';
import '../domain/app_settings.dart';
import '../domain/local_settings.dart';
import 'about_screen.dart';
import 'account_settings_section.dart';
import 'local_settings_providers.dart';
import 'settings_providers.dart';
import 'settings_section_header.dart';

/// Tela de Configurações.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 36),
            children: const [
              _ProfileHeaderCard(),
              _FinanceSection(),
              _ExpenseDefaultsSection(),
              _AppearanceSection(),
              _NotificationsSection(),
              _ReceiptsSection(),
              _PrivacySection(),
              AccountSettingsSection(),
              AboutSettingsSection(),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileHeaderCard extends ConsumerWidget {
  const _ProfileHeaderCard();

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final appUser = ref.watch(currentAppUserProvider).value;
    final firebaseUser = ref.watch(authStateProvider).value;
    final name = appUser?.name ?? firebaseUser?.displayName ?? 'Sua conta';
    final email = appUser?.email ?? firebaseUser?.email ?? '';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGradient(theme.brightness),
                  borderRadius: BorderRadius.circular(16),
                ),
                alignment: Alignment.center,
                child: Text(
                  _initials(name),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (email.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        email,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                onPressed: () async {
                  await ref.read(authRepositoryProvider).signOut();
                },
                icon: const Icon(Icons.logout_rounded, size: 16),
                label: const Text('Sair'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------
// Aparência
// ---------------------------------------------------------------
class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  static String _sampleDate(DateFormatOption option) {
    final now = DateTime.now();
    final d = now.day.toString().padLeft(2, '0');
    final m = now.month.toString().padLeft(2, '0');
    return switch (option) {
      DateFormatOption.dayMonthYear => '$d/$m/${now.year}',
      DateFormatOption.monthDayYear => '$m/$d/${now.year}',
      DateFormatOption.yearMonthDay => '${now.year}-$m-$d',
    };
  }

  Future<void> _pickDateFormat(
    BuildContext context,
    WidgetRef ref,
    DateFormatOption current,
  ) async {
    final selected = await showDialog<DateFormatOption>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Formato de data'),
        children: [
          for (final option in DateFormatOption.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${option.pattern.toLowerCase()}  ·  ${_sampleDate(option)}',
                    ),
                  ),
                  if (option == current)
                    Icon(
                      Icons.check_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                ],
              ),
            ),
        ],
      ),
    );

    if (selected != null) {
      ref.read(localSettingsProvider.notifier).setDateFormat(selected);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final dateFormat = ref.watch(
      localSettingsProvider.select((s) => s.dateFormat),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsSectionHeader('Aparência'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                value: ThemeMode.system,
                icon: Icon(Icons.brightness_auto_outlined),
                label: Text('Sistema'),
              ),
              ButtonSegment(
                value: ThemeMode.light,
                icon: Icon(Icons.light_mode_outlined),
                label: Text('Claro'),
              ),
              ButtonSegment(
                value: ThemeMode.dark,
                icon: Icon(Icons.dark_mode_outlined),
                label: Text('Escuro'),
              ),
            ],
            selected: {themeMode},
            onSelectionChanged: (selection) => ref
                .read(themeModeProvider.notifier)
                .setThemeMode(selection.first),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.calendar_today_outlined),
          title: const Text('Formato de data'),
          subtitle: Text(_sampleDate(dateFormat)),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _pickDateFormat(context, ref, dateFormat),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Privacidade
// ---------------------------------------------------------------
class _PrivacySection extends ConsumerWidget {
  const _PrivacySection();

  Future<void> _toggleAppLock(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    // Confirma a identidade antes de ligar (evita se trancar para fora)
    // ou desligar (evita que outra pessoa remova a proteção).
    final ok = await ref
        .read(appLockControllerProvider.notifier)
        .verify(
          enable
              ? 'Confirme sua identidade para ativar o bloqueio do app'
              : 'Confirme sua identidade para desativar o bloqueio do app',
        );

    if (!ok) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível confirmar sua identidade.'),
          ),
        );
      }
      return;
    }

    ref.read(localSettingsProvider.notifier).setAppLockEnabled(enable);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hideValues = ref.watch(hideValuesProvider);
    final appLockEnabled = ref.watch(
      localSettingsProvider.select((s) => s.appLockEnabled),
    );
    final lockSupported = ref.watch(appLockSupportedProvider).value ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsSectionHeader('Privacidade'),
        SwitchListTile(
          secondary: const Icon(Icons.visibility_off_outlined),
          title: const Text('Ocultar valores'),
          subtitle: const Text(
            'Mostra R\$ ••••• no lugar dos valores monetários do app.',
          ),
          value: hideValues,
          onChanged: (value) =>
              ref.read(localSettingsProvider.notifier).setHideValues(value),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.lock_outline_rounded),
          title: const Text('Bloquear o app'),
          subtitle: Text(
            lockSupported
                ? 'Pede biometria ou o bloqueio de tela do aparelho ao abrir '
                      'o app e ao voltar após 30 segundos.'
                : 'Indisponível neste aparelho. É preciso ter biometria '
                      'cadastrada ou bloqueio de tela (PIN, padrão ou senha).',
          ),
          value: appLockEnabled,
          onChanged: lockSupported || appLockEnabled
              ? (value) => _toggleAppLock(context, ref, value)
              : null,
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Finanças
// ---------------------------------------------------------------
class _FinanceSection extends ConsumerWidget {
  const _FinanceSection();

  Future<void> _editSavingsGoal(
    BuildContext context,
    WidgetRef ref,
    int? current,
  ) async {
    final result = await showDialog<({int? cents, bool clear})>(
      context: context,
      builder: (_) => _SavingsGoalDialog(currentInCents: current),
    );
    if (result == null) return;

    ref
        .read(appSettingsControllerProvider.notifier)
        .update(
          (s) => result.clear
              ? s.copyWith(clearSavingsGoal: true)
              : s.copyWith(monthlySavingsGoalInCents: result.cents),
        );
  }

  Future<void> _pickStartDay(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final selected = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Dia de início do mês'),
        children: [
          for (var day = 1; day <= 28; day++)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, day),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      day == 1 ? 'Dia 1 (mês de calendário)' : 'Dia $day',
                    ),
                  ),
                  if (day == current)
                    Icon(
                      Icons.check_rounded,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                ],
              ),
            ),
        ],
      ),
    );

    if (selected != null && selected != current) {
      ref
          .read(appSettingsControllerProvider.notifier)
          .update((s) => s.copyWith(financialMonthStartDay: selected));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(appSettingsControllerProvider.notifier);
    final theme = Theme.of(context);

    final startDay = settings.financialMonthStartDay;
    final currentPeriod = FinancialPeriod.currentMonth(
      DateTime.now(),
      startDay,
    );
    final startDaySubtitle = startDay == 1
        ? 'Mês de calendário (dia 1 ao último dia).'
        : 'Dia $startDay · o período atual vai de '
              '${FinancialPeriod.rangeLabel(currentPeriod.year, currentPeriod.month, startDay)}. '
              'O mês leva o nome do mês em que começa.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsSectionHeader('Finanças'),
        ListTile(
          leading: const Icon(Icons.event_repeat_outlined),
          title: const Text('Início do mês financeiro'),
          subtitle: Text(startDaySubtitle),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _pickStartDay(context, ref, startDay),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.fast_forward_rounded),
          title: const Text('Avançar Dashboard ao quitar o mês'),
          subtitle: const Text(
            'Quando todas as contas do mês atual estiverem pagas, abre automaticamente no próximo mês.',
          ),
          value: settings.autoAdvanceSettledMonth,
          onChanged: (value) => controller.update(
            (s) => s.copyWith(autoAdvanceSettledMonth: value),
          ),
        ),
        _CommitmentAlertTile(
          percent: settings.commitmentAlertPercent,
          onChanged: (value) => controller.update(
            (s) => s.copyWith(commitmentAlertPercent: value),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.flag_outlined),
          title: const Text('Meta de economia mensal'),
          subtitle: Text(
            settings.monthlySavingsGoalInCents == null
                ? 'Não definida'
                : CurrencyUtils.formatCents(
                    settings.monthlySavingsGoalInCents!,
                  ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _editSavingsGoal(
            context,
            ref,
            settings.monthlySavingsGoalInCents,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text('Meses na previsão', style: theme.textTheme.bodyLarge),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              for (final months in AppSettings.forecastMonthsOptions)
                ButtonSegment(value: months, label: Text('$months meses')),
            ],
            selected: {settings.forecastMonthsCount},
            onSelectionChanged: (selection) => controller.update(
              (s) => s.copyWith(forecastMonthsCount: selection.first),
            ),
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.repeat_rounded),
          title: const Text('Incluir gastos fixos na previsão'),
          subtitle: const Text('Vale para os meses seguintes ao selecionado.'),
          value: settings.forecastIncludeFixed,
          onChanged: (value) =>
              controller.update((s) => s.copyWith(forecastIncludeFixed: value)),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.credit_score_outlined),
          title: const Text('Incluir parcelas na previsão'),
          subtitle: const Text('Vale para os meses seguintes ao selecionado.'),
          value: settings.forecastIncludeInstallments,
          onChanged: (value) => controller.update(
            (s) => s.copyWith(forecastIncludeInstallments: value),
          ),
        ),
      ],
    );
  }
}

/// Slider do limite de alerta; só grava ao soltar, evitando uma escrita por passo.
class _CommitmentAlertTile extends StatefulWidget {
  const _CommitmentAlertTile({required this.percent, required this.onChanged});

  final int percent;
  final ValueChanged<int> onChanged;

  @override
  State<_CommitmentAlertTile> createState() => _CommitmentAlertTileState();
}

class _CommitmentAlertTileState extends State<_CommitmentAlertTile> {
  late double _value = widget.percent.toDouble();

  @override
  void didUpdateWidget(covariant _CommitmentAlertTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.percent != widget.percent) {
      _value = widget.percent.toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(Icons.warning_amber_rounded),
          title: const Text('Alerta de comprometimento'),
          subtitle: Text(
            'Destacar o card de Renda a partir de ${_value.round()}% '
            'da renda comprometida.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Slider(
            value: _value,
            min: 50,
            max: 100,
            divisions: 10,
            label: '${_value.round()}%',
            onChanged: (v) => setState(() => _value = v),
            onChangeEnd: (v) => widget.onChanged(v.round()),
          ),
        ),
      ],
    );
  }
}

class _SavingsGoalDialog extends StatefulWidget {
  const _SavingsGoalDialog({this.currentInCents});

  final int? currentInCents;

  @override
  State<_SavingsGoalDialog> createState() => _SavingsGoalDialogState();
}

class _SavingsGoalDialogState extends State<_SavingsGoalDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.currentInCents != null
        ? CurrencyUtils.formatCentsForInput(widget.currentInCents!)
        : '',
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final cents = CurrencyUtils.parseToCents(_controller.text);
    if (cents == null || cents <= 0) {
      setState(() => _error = 'Informe um valor maior que zero.');
      return;
    }
    Navigator.pop(context, (cents: cents, clear: false));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Meta de economia mensal'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: 'Quanto quer guardar por mês',
          prefixText: 'R\$ ',
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        if (widget.currentInCents != null)
          TextButton(
            onPressed: () => Navigator.pop(context, (cents: null, clear: true)),
            child: const Text('Remover meta'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _save, child: const Text('Salvar')),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Padrões de despesa
// ---------------------------------------------------------------
class _ExpenseDefaultsSection extends ConsumerWidget {
  const _ExpenseDefaultsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final controller = ref.read(appSettingsControllerProvider.notifier);
    final theme = Theme.of(context);
    final methods = ref.watch(paymentMethodsProvider).value ?? const [];
    final categoryOptions = ref.watch(expenseCategoryOptionsProvider);
    final customCount = settings.customCategories.length;

    // Se a forma padrão foi removida, mostra "Nenhuma" sem apagar a preferência.
    final validMethodId =
        methods.any((m) => m.id == settings.defaultPaymentMethodId)
        ? settings.defaultPaymentMethodId
        : null;

    final validCategoryKey =
        categoryOptions.any((c) => c.key == settings.defaultCategoryKey)
        ? settings.defaultCategoryKey
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsSectionHeader('Padrões de despesa'),
        ListTile(
          leading: const Icon(Icons.category_outlined),
          title: const Text('Categorias de despesas'),
          subtitle: Text(
            customCount == 0
                ? '${ExpenseCategory.values.length} padrão · toque para criar novas'
                : '${ExpenseCategory.values.length} padrão · $customCount '
                      '${customCount == 1 ? 'personalizada' : 'personalizadas'}',
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => context.push('/expense-categories'),
        ),
        ListTile(
          leading: const Icon(Icons.home_outlined),
          title: const Text('Endereço de casa (compras online)'),
          subtitle: Text(
            settings.homeLocation?.displayLabel ??
                'Não definido · usado como atalho para compras pela internet',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: settings.homeLocation != null
              ? IconButton(
                  tooltip: 'Remover endereço de casa',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => controller.update(
                    (s) => s.copyWith(clearHomeLocation: true),
                  ),
                )
              : const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            final picked = await showLocationPickerSheet(
              context,
              initialLocation: settings.homeLocation,
              title: 'Endereço de casa',
              showHomeShortcut: false,
            );
            if (picked != null) {
              controller.update((s) => s.copyWith(homeLocation: picked));
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Text(
            'Preenchem o formulário de nova despesa. Você ainda pode mudar '
            'em cada lançamento.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: DropdownButtonFormField<String?>(
            key: ValueKey('default_pm_$validMethodId'),
            initialValue: validMethodId,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Forma de pagamento padrão (pessoal)',
              prefixIcon: Icon(Icons.credit_card_outlined),
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('Nenhuma'),
              ),
              for (final method in methods)
                DropdownMenuItem<String?>(
                  value: method.id,
                  child: Text(
                    '${method.name} (${method.type.label})',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) => controller.update(
              (s) => value == null
                  ? s.copyWith(clearDefaultPaymentMethod: true)
                  : s.copyWith(defaultPaymentMethodId: value),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: DropdownButtonFormField<String?>(
            key: ValueKey(
              'default_cat_${categoryOptions.length}_$validCategoryKey',
            ),
            initialValue: validCategoryKey,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Categoria padrão',
              prefixIcon: Icon(Icons.category_outlined),
            ),
            items: [
              DropdownMenuItem<String?>(
                value: null,
                child: Text('Padrão do app (${ExpenseCategory.food.label})'),
              ),
              for (final option in categoryOptions)
                DropdownMenuItem<String?>(
                  value: option.key,
                  child: Row(
                    children: [
                      Icon(option.icon, size: 20),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          option.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            onChanged: (value) {
              if (value == null) {
                controller.update((s) => s.copyWith(clearDefaultCategory: true));
                return;
              }
              final selected = categoryOptions.firstWhere(
                (o) => o.key == value,
              );
              controller.update(
                (s) => selected.isCustom
                    ? s.copyWith(defaultCustomCategoryId: selected.customId)
                    : s.copyWith(defaultCategory: selected.builtInCategory),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Divisão padrão em grupos',
            style: theme.textTheme.bodyLarge,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: SegmentedButton<SplitType>(
            showSelectedIcon: false,
            segments: [
              for (final type in SplitType.values)
                ButtonSegment(value: type, label: Text(type.label)),
            ],
            selected: {settings.defaultSplitType},
            onSelectionChanged: (selection) => controller.update(
              (s) => s.copyWith(defaultSplitType: selection.first),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Recibos
// ---------------------------------------------------------------
class _ReceiptsSection extends ConsumerWidget {
  const _ReceiptsSection();

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(0)} KB';
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  Future<void> _confirmClearCache(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Limpar cache de recibos'),
        content: const Text(
          'Remove as cópias salvas neste aparelho. Os recibos continuam na '
          'nuvem e são baixados de novo quando você abri-los. Envios '
          'pendentes não são afetados.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Limpar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final freed = await ref.read(ociGatewayServiceProvider).clearCache();
    ref.invalidate(receiptCacheSizeProvider);

    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${_formatBytes(freed)} liberados.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(localSettingsProvider);
    final controller = ref.read(localSettingsProvider.notifier);
    final cacheSize = ref.watch(receiptCacheSizeProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsSectionHeader('Recibos'),
        _ReceiptQualityTile(
          quality: local.receiptQuality,
          onChanged: controller.setReceiptQuality,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.wifi_rounded),
          title: const Text('Enviar anexos só no Wi-Fi'),
          subtitle: const Text(
            'Economiza dados móveis. Os recibos ficam na fila e sobem quando '
            'houver Wi-Fi. O botão de sincronizar força o envio.',
          ),
          value: local.uploadOnWifiOnly,
          onChanged: (value) {
            controller.setUploadOnWifiOnly(value);
            // Ao desligar, libera o que estava esperando Wi-Fi.
            if (!value) {
              ref.read(receiptSyncServiceProvider).syncPending();
            }
          },
        ),
        ListTile(
          leading: const Icon(Icons.cleaning_services_outlined),
          title: const Text('Limpar cache de recibos'),
          subtitle: Text(
            cacheSize.when(
              data: (bytes) => 'Ocupando ${_formatBytes(bytes)} neste aparelho',
              loading: () => 'Calculando...',
              error: (_, _) => 'Não foi possível calcular o tamanho',
            ),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => _confirmClearCache(context, ref),
        ),
      ],
    );
  }
}

/// Slider de qualidade da compressão; grava só ao soltar.
class _ReceiptQualityTile extends StatefulWidget {
  const _ReceiptQualityTile({required this.quality, required this.onChanged});

  final int quality;
  final ValueChanged<int> onChanged;

  @override
  State<_ReceiptQualityTile> createState() => _ReceiptQualityTileState();
}

class _ReceiptQualityTileState extends State<_ReceiptQualityTile> {
  late double _value = widget.quality.toDouble();

  @override
  void didUpdateWidget(covariant _ReceiptQualityTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quality != widget.quality) {
      _value = widget.quality.toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListTile(
          leading: const Icon(Icons.photo_size_select_large_outlined),
          title: const Text('Qualidade das fotos de recibo'),
          subtitle: Text(
            '${_value.round()}% · menor qualidade gera arquivos menores, '
            'mas os valores podem ficar menos nítidos. Vale para novas fotos.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Slider(
            value: _value,
            min: LocalSettings.minReceiptQuality.toDouble(),
            max: LocalSettings.maxReceiptQuality.toDouble(),
            divisions:
                (LocalSettings.maxReceiptQuality -
                    LocalSettings.minReceiptQuality) ~/
                5,
            label: '${_value.round()}%',
            onChanged: (v) => setState(() => _value = v),
            onChangeEnd: (v) => widget.onChanged(v.round()),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------
// Notificações
// ---------------------------------------------------------------
class _NotificationsSection extends ConsumerWidget {
  const _NotificationsSection();

  /// Pede permissão ao ligar qualquer lembrete; só salva se for concedida.
  Future<void> _change(
    BuildContext context,
    WidgetRef ref, {
    required bool enable,
    required AppSettings Function(AppSettings current) change,
  }) async {
    if (enable) {
      final granted = await ref
          .read(notificationServiceProvider)
          .requestPermission();
      if (!granted) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Permissão de notificação negada. Ative nas configurações do '
                'sistema para receber lembretes.',
              ),
            ),
          );
        }
        return;
      }
    }
    ref.read(appSettingsControllerProvider.notifier).update(change);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(appSettingsProvider);
    final supported = ref.watch(notificationServiceProvider).isSupported;
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SettingsSectionHeader('Notificações'),
        if (!supported)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Notificações estão disponíveis apenas em Android, iOS e macOS.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.repeat_rounded),
          title: const Text('Vencimento de gastos fixos'),
          value: settings.notifyFixedDue,
          onChanged: supported
              ? (v) => _change(
                  context,
                  ref,
                  enable: v,
                  change: (s) => s.copyWith(notifyFixedDue: v),
                )
              : null,
        ),
        if (settings.notifyFixedDue)
          _LeadDaysField(
            label: 'Avisar',
            days: settings.fixedDueLeadDays,
            onChanged: (d) => ref
                .read(appSettingsControllerProvider.notifier)
                .update((s) => s.copyWith(fixedDueLeadDays: d)),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.credit_card_outlined),
          title: const Text('Vencimento da fatura do cartão'),
          value: settings.notifyCardDue,
          onChanged: supported
              ? (v) => _change(
                  context,
                  ref,
                  enable: v,
                  change: (s) => s.copyWith(notifyCardDue: v),
                )
              : null,
        ),
        if (settings.notifyCardDue)
          _LeadDaysField(
            label: 'Avisar',
            days: settings.cardDueLeadDays,
            onChanged: (d) => ref
                .read(appSettingsControllerProvider.notifier)
                .update((s) => s.copyWith(cardDueLeadDays: d)),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.speed_outlined),
          title: const Text('Alerta de limite do cartão'),
          value: settings.cardLimitAlertPercent != null,
          onChanged: supported
              ? (v) => _change(
                  context,
                  ref,
                  enable: v,
                  change: (s) => v
                      ? s.copyWith(cardLimitAlertPercent: 80)
                      : s.copyWith(clearCardLimitAlert: true),
                )
              : null,
        ),
        if (settings.cardLimitAlertPercent != null)
          _LimitAlertSlider(
            percent: settings.cardLimitAlertPercent!,
            onChanged: (p) => ref
                .read(appSettingsControllerProvider.notifier)
                .update((s) => s.copyWith(cardLimitAlertPercent: p)),
          ),
        SwitchListTile(
          secondary: const Icon(Icons.groups_outlined),
          title: const Text('Dívidas pendentes em grupos'),
          subtitle: const Text('No máximo um aviso por semana.'),
          value: settings.notifyGroupDebts,
          onChanged: supported
              ? (v) => _change(
                  context,
                  ref,
                  enable: v,
                  change: (s) => s.copyWith(notifyGroupDebts: v),
                )
              : null,
        ),
        _LeadDaysField(
          label: 'Aviso obrigatório no Dashboard',
          days: settings.groupDebtLeadDays,
          onChanged: (d) => ref
              .read(appSettingsControllerProvider.notifier)
              .update((s) => s.copyWith(groupDebtLeadDays: d)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text(
            'Lembretes de vencimento são agendados no aparelho para os '
            'próximos 3 meses a cada vez que você abre o app. Alertas de '
            'limite e dívidas aparecem quando o app é aberto ou atualizado. '
            'As notificações não mostram valores em R\$.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _LeadDaysField extends StatelessWidget {
  const _LeadDaysField({
    required this.label,
    required this.days,
    required this.onChanged,
  });

  final String label;
  final int days;
  final ValueChanged<int> onChanged;

  static String _text(int d) => switch (d) {
    0 => 'No dia do vencimento',
    1 => '1 dia antes',
    _ => '$d dias antes',
  };

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
      child: DropdownButtonFormField<int>(
        key: ValueKey('lead_$days'),
        initialValue: days,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (var d = 0; d <= 7; d++)
            DropdownMenuItem(value: d, child: Text(_text(d))),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}

/// Slider do % do limite do cartão; grava só ao soltar.
class _LimitAlertSlider extends StatefulWidget {
  const _LimitAlertSlider({required this.percent, required this.onChanged});

  final int percent;
  final ValueChanged<int> onChanged;

  @override
  State<_LimitAlertSlider> createState() => _LimitAlertSliderState();
}

class _LimitAlertSliderState extends State<_LimitAlertSlider> {
  late double _value = widget.percent.toDouble();

  @override
  void didUpdateWidget(covariant _LimitAlertSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.percent != widget.percent) {
      _value = widget.percent.toDouble();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Avisar ao usar ${_value.round()}% do limite'),
          Slider(
            value: _value,
            min: 50,
            max: 100,
            divisions: 10,
            label: '${_value.round()}%',
            onChanged: (v) => setState(() => _value = v),
            onChangeEnd: (v) => widget.onChanged(v.round()),
          ),
        ],
      ),
    );
  }
}
