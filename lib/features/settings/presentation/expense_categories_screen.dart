import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../expenses/domain/custom_expense_category.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/presentation/expense_category_ui.dart';
import 'settings_providers.dart';
import 'settings_section_header.dart';

/// Abre o modal para cadastrar ou editar uma categoria personalizada.
/// Retorna a categoria salva, ou `null` se o usuário cancelar.
Future<CustomExpenseCategory?> showCustomCategoryFormSheet(
  BuildContext context, {
  CustomExpenseCategory? existing,
}) {
  return showModalBottomSheet<CustomExpenseCategory>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _CustomCategoryFormSheet(existing: existing),
  );
}

/// Tela de gerenciamento de categorias de despesas nas Configurações.
class ExpenseCategoriesScreen extends ConsumerWidget {
  const ExpenseCategoriesScreen({super.key});

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    CustomExpenseCategory category,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir categoria'),
        content: Text(
          'Deseja remover "${category.name}" da lista de categorias?\n\n'
          'As despesas já lançadas com ela continuam mostrando esse nome.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      ref
          .read(appSettingsControllerProvider.notifier)
          .removeCustomCategory(category.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final customCategories = ref.watch(
      appSettingsProvider.select((s) => s.customCategories),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Categorias de despesas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showCustomCategoryFormSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Nova categoria'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
        children: [
          const SettingsSectionHeader('Suas categorias'),
          if (customCategories.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Icon(
                        Icons.category_outlined,
                        size: 40,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Nenhuma categoria personalizada ainda',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Crie categorias como Educação, Pets, Viagens ou Assinaturas '
                        'para organizar melhor seus gastos.',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.tonalIcon(
                        onPressed: () => showCustomCategoryFormSheet(context),
                        icon: const Icon(Icons.add),
                        label: const Text('Cadastrar categoria'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            ...customCategories.map((cat) {
              final color = cat.color(brightness);
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: color.withValues(alpha: 0.16),
                      foregroundColor: color,
                      child: Icon(cat.icon),
                    ),
                    title: Text(
                      cat.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Editar categoria',
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => showCustomCategoryFormSheet(
                            context,
                            existing: cat,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Excluir categoria',
                          icon: Icon(
                            Icons.delete_outline,
                            color: theme.colorScheme.error,
                          ),
                          onPressed: () => _confirmDelete(context, ref, cat),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          const SizedBox(height: 8),
          const SettingsSectionHeader('Categorias padrão do app'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Text(
              'Sempre disponíveis em despesas pessoais, fixas e grupos.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          ...ExpenseCategory.values.map(
            (cat) => ListTile(
              leading: CircleAvatar(
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                foregroundColor: theme.colorScheme.onSurfaceVariant,
                child: Icon(cat.icon, size: 20),
              ),
              title: Text(cat.label),
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomCategoryFormSheet extends ConsumerStatefulWidget {
  const _CustomCategoryFormSheet({this.existing});

  final CustomExpenseCategory? existing;

  @override
  ConsumerState<_CustomCategoryFormSheet> createState() =>
      _CustomCategoryFormSheetState();
}

class _CustomCategoryFormSheetState
    extends ConsumerState<_CustomCategoryFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late String _selectedIconKey;
  late String _selectedColorKey;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _selectedIconKey =
        existing?.iconKey ?? CustomExpenseCategory.defaultIconKey;
    _selectedColorKey =
        existing?.colorKey ?? customCategoryColorChoices.first.key;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  String? _validateName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length < 2) {
      return 'Informe um nome com pelo menos 2 caracteres.';
    }
    if (trimmed.length > 32) {
      return 'Use no máximo 32 caracteres.';
    }

    final normalized = trimmed.toLowerCase();
    final matchesBuiltIn = ExpenseCategory.values.any(
      (c) => c.label.toLowerCase() == normalized,
    );
    if (matchesBuiltIn) {
      return 'Já existe uma categoria padrão com esse nome.';
    }

    final existingCustom = ref.read(appSettingsProvider).customCategories;
    final matchesCustom = existingCustom.any(
      (c) =>
          c.id != widget.existing?.id &&
          c.name.trim().toLowerCase() == normalized,
    );
    if (matchesCustom) {
      return 'Você já cadastrou uma categoria com esse nome.';
    }

    return null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;

    final category = CustomExpenseCategory(
      id: widget.existing?.id ?? 'custom_${const Uuid().v4()}',
      name: _nameController.text.trim(),
      iconKey: _selectedIconKey,
      colorKey: _selectedColorKey,
    );

    final controller = ref.read(appSettingsControllerProvider.notifier);
    if (_isEditing) {
      controller.updateCustomCategory(category);
    } else {
      controller.addCustomCategory(category);
    }

    Navigator.pop(context, category);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final activeColor = colorForCustomCategory(
      colorKey: _selectedColorKey,
      fallbackSeed: _selectedColorKey,
      brightness: brightness,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: activeColor.withValues(alpha: 0.16),
                    foregroundColor: activeColor,
                    child: Icon(iconForCustomCategory(_selectedIconKey)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _isEditing ? 'Editar categoria' : 'Nova categoria',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                autofocus: !_isEditing,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 32,
                decoration: const InputDecoration(
                  labelText: 'Nome da categoria',
                  hintText: 'Ex: Educação, Pets, Viagens',
                  prefixIcon: Icon(Icons.label_outline),
                ),
                validator: _validateName,
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
              Text(
                'Ícone',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: customCategoryIconChoices.map((choice) {
                  final selected = choice.key == _selectedIconKey;
                  return Tooltip(
                    message: choice.label,
                    child: InkWell(
                      onTap: () =>
                          setState(() => _selectedIconKey = choice.key),
                      borderRadius: BorderRadius.circular(12),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: selected
                              ? activeColor.withValues(alpha: 0.18)
                              : theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? activeColor
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Icon(
                          choice.icon,
                          size: 22,
                          color: selected
                              ? activeColor
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text(
                'Cor',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: customCategoryColorChoices.map((choice) {
                  final color = choice.resolve(brightness);
                  final selected = choice.key == _selectedColorKey;
                  return Tooltip(
                    message: choice.label,
                    child: InkWell(
                      onTap: () =>
                          setState(() => _selectedColorKey = choice.key),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? theme.colorScheme.onSurface
                                : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check,
                                size: 18,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _save,
                child: Text(
                  _isEditing ? 'Salvar alterações' : 'Cadastrar categoria',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
