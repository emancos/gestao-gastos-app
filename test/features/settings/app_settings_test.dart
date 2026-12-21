import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/custom_expense_category.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense_location.dart';
import 'package:gestao_contas_app/features/settings/domain/app_settings.dart';

void main() {
  group('AppSettings', () {
    test('conta antiga sem o campo settings usa os padrões', () {
      final settings = AppSettings.fromMap(null);

      expect(settings.financialMonthStartDay, 1);
      expect(settings.commitmentAlertPercent, 80);
      expect(settings.forecastMonthsCount, 6);
      expect(settings.forecastIncludeFixed, isTrue);
      expect(settings.defaultCategory, isNull);
      expect(settings.defaultPaymentMethodId, isNull);
      expect(settings.defaultSplitType, SplitType.equal);
    });

    test('valores inválidos são normalizados', () {
      final settings = AppSettings.fromMap({
        'financialMonthStartDay': 40,
        'commitmentAlertPercent': 10,
        'forecastMonthsCount': 5,
        'monthlySavingsGoalInCents': -100,
        'fixedDueLeadDays': 99,
      });

      expect(settings.financialMonthStartDay, 28);
      expect(settings.commitmentAlertPercent, 50);
      expect(settings.forecastMonthsCount, 6);
      expect(settings.monthlySavingsGoalInCents, isNull);
      expect(settings.fixedDueLeadDays, 7);
    });

    test('toMap e fromMap preservam os padrões de despesa', () {
      final original = const AppSettings().copyWith(
        defaultCategory: ExpenseCategory.transport,
        defaultPaymentMethodId: 'pm_nubank',
        defaultSplitType: SplitType.exact,
        monthlySavingsGoalInCents: 50000,
        forecastMonthsCount: 12,
      );

      final restored = AppSettings.fromMap(original.toMap());

      expect(restored.defaultCategory, ExpenseCategory.transport);
      expect(restored.defaultPaymentMethodId, 'pm_nubank');
      expect(restored.defaultSplitType, SplitType.exact);
      expect(restored.monthlySavingsGoalInCents, 50000);
      expect(restored.forecastMonthsCount, 12);
    });

    test('copyWith consegue limpar valores opcionais', () {
      final settings = const AppSettings()
          .copyWith(
            defaultCategory: ExpenseCategory.health,
            defaultPaymentMethodId: 'pm_1',
            monthlySavingsGoalInCents: 1000,
          )
          .copyWith(
            clearDefaultCategory: true,
            clearDefaultPaymentMethod: true,
            clearSavingsGoal: true,
          );

      expect(settings.defaultCategory, isNull);
      expect(settings.defaultPaymentMethodId, isNull);
      expect(settings.monthlySavingsGoalInCents, isNull);
    });

    test('persiste categorias personalizadas e categoria padrão personalizada', () {
      const pets = CustomExpenseCategory(
        id: 'custom_pets',
        name: 'Pets',
        iconKey: 'pets',
        colorKey: 'teal',
      );
      const edu = CustomExpenseCategory(
        id: 'custom_edu',
        name: 'Educação',
        iconKey: 'school',
        colorKey: 'indigo',
      );

      final original = const AppSettings().copyWith(
        customCategories: const [pets, edu],
        defaultCustomCategoryId: pets.id,
      );

      final restored = AppSettings.fromMap(original.toMap());

      expect(restored.customCategories, [pets, edu]);
      expect(restored.defaultCategory, isNull);
      expect(restored.defaultCustomCategoryId, 'custom_pets');
      expect(restored.defaultCategoryKey, 'custom_pets');

      final switchedToBuiltIn = restored.copyWith(
        defaultCategory: ExpenseCategory.food,
      );
      expect(switchedToBuiltIn.defaultCategory, ExpenseCategory.food);
      expect(switchedToBuiltIn.defaultCustomCategoryId, isNull);
      expect(switchedToBuiltIn.defaultCategoryKey, 'food');
    });

    test('persiste e limpa endereço de casa (homeLocation)', () {
      const home = ExpenseLocation(
        name: 'Casa',
        address: 'Rua Exemplo, 123, Caicó - RN, 59300-000',
        postalCode: '59300-000',
        latitude: -6.4581,
        longitude: -37.0977,
        source: ExpenseLocationSource.search,
      );

      final original = const AppSettings().copyWith(homeLocation: home);
      final restored = AppSettings.fromMap(original.toMap());

      expect(restored.homeLocation, home);

      final cleared = restored.copyWith(clearHomeLocation: true);
      expect(cleared.homeLocation, isNull);
    });
  });
}
