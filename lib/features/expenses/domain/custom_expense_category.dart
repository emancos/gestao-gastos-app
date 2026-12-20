import 'expense.dart';

/// Categoria de despesa personalizada cadastrada pelo usuário nas Configurações.
class CustomExpenseCategory {
  const CustomExpenseCategory({
    required this.id,
    required this.name,
    this.iconKey = defaultIconKey,
    this.colorKey,
  });

  static const String defaultIconKey = 'tag';

  final String id;
  final String name;
  final String iconKey;
  final String? colorKey;

  CustomExpenseCategory copyWith({
    String? id,
    String? name,
    String? iconKey,
    String? colorKey,
    bool clearColor = false,
  }) {
    return CustomExpenseCategory(
      id: id ?? this.id,
      name: name ?? this.name,
      iconKey: iconKey ?? this.iconKey,
      colorKey: clearColor ? null : (colorKey ?? this.colorKey),
    );
  }

  factory CustomExpenseCategory.fromMap(Map<String, dynamic> map) {
    final id = (map['id'] as String?)?.trim() ?? '';
    final name = (map['name'] as String?)?.trim() ?? '';
    final iconKey = (map['iconKey'] as String?)?.trim();
    final colorKey = (map['colorKey'] as String?)?.trim();

    return CustomExpenseCategory(
      id: id,
      name: name,
      iconKey: (iconKey != null && iconKey.isNotEmpty)
          ? iconKey
          : defaultIconKey,
      colorKey: (colorKey != null && colorKey.isNotEmpty) ? colorKey : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name.trim(),
      'iconKey': iconKey,
      if (colorKey != null && colorKey!.isNotEmpty) 'colorKey': colorKey,
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is CustomExpenseCategory &&
            other.id == id &&
            other.name == name &&
            other.iconKey == iconKey &&
            other.colorKey == colorKey);
  }

  @override
  int get hashCode => Object.hash(id, name, iconKey, colorKey);
}

/// Representação unificada de uma opção de categoria (padrão ou personalizada)
/// para uso em seletores e listagens.
class ExpenseCategoryOption {
  const ExpenseCategoryOption.builtIn(this.builtInCategory)
    : customCategory = null;

  const ExpenseCategoryOption.custom(CustomExpenseCategory custom)
    : builtInCategory = ExpenseCategory.other,
      customCategory = custom;

  final ExpenseCategory builtInCategory;
  final CustomExpenseCategory? customCategory;

  bool get isCustom => customCategory != null;

  /// Chave única para comparação em dropdowns e mapas.
  String get key => customCategory?.id ?? builtInCategory.name;

  String get label => customCategory?.name ?? builtInCategory.label;

  String? get customId => customCategory?.id;

  String? get customIconKey => customCategory?.iconKey;

  String? get customColorKey => customCategory?.colorKey;

  /// Monta a lista completa de categorias colocando as personalizadas antes
  /// de "Outros", para manter "Outros" sempre por último.
  static List<ExpenseCategoryOption> buildAll(
    List<CustomExpenseCategory> customCategories,
  ) {
    final result = <ExpenseCategoryOption>[];
    for (final cat in ExpenseCategory.values) {
      if (cat == ExpenseCategory.other) continue;
      result.add(ExpenseCategoryOption.builtIn(cat));
    }
    for (final custom in customCategories) {
      result.add(ExpenseCategoryOption.custom(custom));
    }
    result.add(const ExpenseCategoryOption.builtIn(ExpenseCategory.other));
    return result;
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ExpenseCategoryOption && other.key == key);
  }

  @override
  int get hashCode => key.hashCode;
}
