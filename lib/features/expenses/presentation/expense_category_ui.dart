import 'package:material_ui/material_ui.dart';

import '../domain/expense.dart';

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
