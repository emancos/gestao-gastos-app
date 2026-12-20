import 'package:material_ui/material_ui.dart';

import '../domain/custom_expense_category.dart';
import '../domain/expense.dart';

/// Opção de ícone disponível ao cadastrar uma categoria personalizada.
class CustomCategoryIconChoice {
  const CustomCategoryIconChoice({
    required this.key,
    required this.label,
    required this.icon,
  });

  final String key;
  final String label;
  final IconData icon;
}

/// Opção de cor harmônica (tema claro e escuro) para categorias personalizadas.
class CustomCategoryColorChoice {
  const CustomCategoryColorChoice({
    required this.key,
    required this.label,
    required this.light,
    required this.dark,
  });

  final String key;
  final String label;
  final Color light;
  final Color dark;

  Color resolve(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

const List<CustomCategoryIconChoice> customCategoryIconChoices = [
  CustomCategoryIconChoice(
    key: 'tag',
    label: 'Etiqueta',
    icon: Icons.label_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'school',
    label: 'Educação',
    icon: Icons.school_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'pets',
    label: 'Pets',
    icon: Icons.pets_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'flight',
    label: 'Viagens',
    icon: Icons.flight_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'fitness',
    label: 'Esportes',
    icon: Icons.fitness_center_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'subscriptions',
    label: 'Assinaturas',
    icon: Icons.subscriptions_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'cafe',
    label: 'Café',
    icon: Icons.local_cafe_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'gift',
    label: 'Presentes',
    icon: Icons.card_giftcard_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'work',
    label: 'Trabalho',
    icon: Icons.work_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'child',
    label: 'Família',
    icon: Icons.child_care_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'build',
    label: 'Manutenção',
    icon: Icons.build_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'savings',
    label: 'Investimentos',
    icon: Icons.savings_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'phone',
    label: 'Tecnologia',
    icon: Icons.smartphone_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'clothing',
    label: 'Vestuário',
    icon: Icons.checkroom_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'beauty',
    label: 'Cuidados',
    icon: Icons.spa_rounded,
  ),
  CustomCategoryIconChoice(
    key: 'music',
    label: 'Cultura',
    icon: Icons.music_note_rounded,
  ),
];

const List<CustomCategoryColorChoice> customCategoryColorChoices = [
  CustomCategoryColorChoice(
    key: 'teal',
    label: 'Verde-água',
    light: Color(0xFF0D9488),
    dark: Color(0xFF2DD4BF),
  ),
  CustomCategoryColorChoice(
    key: 'indigo',
    label: 'Índigo',
    light: Color(0xFF4F46E5),
    dark: Color(0xFF818CF8),
  ),
  CustomCategoryColorChoice(
    key: 'rose',
    label: 'Rosa',
    light: Color(0xFFE11D48),
    dark: Color(0xFFFB7185),
  ),
  CustomCategoryColorChoice(
    key: 'amber',
    label: 'Âmbar',
    light: Color(0xFFB45309),
    dark: Color(0xFFFCD34D),
  ),
  CustomCategoryColorChoice(
    key: 'cyan',
    label: 'Ciano',
    light: Color(0xFF0891B2),
    dark: Color(0xFF22D3EE),
  ),
  CustomCategoryColorChoice(
    key: 'emerald',
    label: 'Esmeralda',
    light: Color(0xFF059669),
    dark: Color(0xFF34D399),
  ),
  CustomCategoryColorChoice(
    key: 'violet',
    label: 'Violeta',
    light: Color(0xFF7C3AED),
    dark: Color(0xFFA78BFA),
  ),
  CustomCategoryColorChoice(
    key: 'coral',
    label: 'Coral',
    light: Color(0xFFDC2626),
    dark: Color(0xFFF87171),
  ),
];

IconData iconForCustomCategory(String? iconKey) {
  for (final choice in customCategoryIconChoices) {
    if (choice.key == iconKey) return choice.icon;
  }
  return Icons.label_rounded;
}

Color colorForCustomCategory({
  String? colorKey,
  required String fallbackSeed,
  required Brightness brightness,
}) {
  if (colorKey != null && colorKey.isNotEmpty) {
    for (final choice in customCategoryColorChoices) {
      if (choice.key == colorKey) return choice.resolve(brightness);
    }
  }
  final index = fallbackSeed.hashCode.abs() % customCategoryColorChoices.length;
  return customCategoryColorChoices[index].resolve(brightness);
}

extension ExpenseCategoryUi on ExpenseCategory {
  IconData get icon => switch (this) {
    ExpenseCategory.food => Icons.restaurant_rounded,
    ExpenseCategory.transport => Icons.directions_car_rounded,
    ExpenseCategory.housing => Icons.home_rounded,
    ExpenseCategory.bills => Icons.receipt_long_rounded,
    ExpenseCategory.shopping => Icons.shopping_bag_rounded,
    ExpenseCategory.leisure => Icons.celebration_rounded,
    ExpenseCategory.health => Icons.medical_services_rounded,
    ExpenseCategory.other => Icons.category_rounded,
  };
}

extension CustomExpenseCategoryUi on CustomExpenseCategory {
  IconData get icon => iconForCustomCategory(iconKey);

  Color color(Brightness brightness) => colorForCustomCategory(
    colorKey: colorKey,
    fallbackSeed: id,
    brightness: brightness,
  );
}

extension ExpenseCategoryOptionUi on ExpenseCategoryOption {
  IconData get icon =>
      isCustom ? iconForCustomCategory(customIconKey) : builtInCategory.icon;
}

extension ExpenseCategoryDisplayUi on Expense {
  IconData get categoryIcon => customCategoryId != null
      ? iconForCustomCategory(customCategoryIconKey)
      : category.icon;
}
