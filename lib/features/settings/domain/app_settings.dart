import '../../../core/utils/split_calculator.dart';
import '../../expenses/domain/custom_expense_category.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/domain/expense_location.dart';

/// Preferências do usuário que acompanham a conta em qualquer aparelho.
///
/// Firestore: campo `settings` (mapa) dentro de `users/{uid}`.
/// Preferências específicas do aparelho (ocultar valores, bloqueio por
/// biometria, só Wi-Fi, qualidade de recibo, formato de data) ficam em
/// armazenamento local e NÃO entram aqui.
class AppSettings {
  const AppSettings({
    this.financialMonthStartDay = 1,
    this.commitmentAlertPercent = 80,
    this.monthlySavingsGoalInCents,
    this.forecastMonthsCount = 6,
    this.forecastIncludeFixed = true,
    this.forecastIncludeInstallments = true,
    this.autoAdvanceSettledMonth = true,
    this.defaultPaymentMethodId,
    this.defaultCategory,
    this.defaultCustomCategoryId,
    this.customCategories = const [],
    this.homeLocation,
    this.defaultSplitType = SplitType.equal,
    this.notifyFixedDue = false,
    this.fixedDueLeadDays = 2,
    this.notifyCardDue = false,
    this.cardDueLeadDays = 3,
    this.cardLimitAlertPercent,
    this.notifyGroupDebts = false,
    this.groupDebtLeadDays = 3,
  });

  /// Valores válidos para [forecastMonthsCount].
  static const List<int> forecastMonthsOptions = [3, 6, 12];

  /// Dia em que o "mês financeiro" começa (1 a 28). 1 = mês de calendário.
  final int financialMonthStartDay;

  /// A partir de qual % da renda comprometida o Dashboard muda para o alerta (50 a 100).
  final int commitmentAlertPercent;

  /// Meta de economia mensal em centavos (null = sem meta).
  final int? monthlySavingsGoalInCents;

  /// Quantidade de meses exibidos na previsão (3, 6 ou 12).
  final int forecastMonthsCount;
  final bool forecastIncludeFixed;
  final bool forecastIncludeInstallments;

  /// Avança o Dashboard automaticamente para o próximo mês em aberto quando
  /// todas as contas (individuais + fixas) do mês atual estão quitadas.
  final bool autoAdvanceSettledMonth;

  /// Padrões do formulário de nova despesa.
  final String? defaultPaymentMethodId;
  final ExpenseCategory? defaultCategory;
  final String? defaultCustomCategoryId;

  /// Categorias personalizadas cadastradas pelo usuário.
  final List<CustomExpenseCategory> customCategories;

  /// Endereço padrão de casa, usado como atalho para compras pela internet.
  final ExpenseLocation? homeLocation;
  final SplitType defaultSplitType;

  /// Chave da categoria padrão efetiva (personalizada ou padrão do app).
  String? get defaultCategoryKey =>
      (defaultCustomCategoryId != null && defaultCustomCategoryId!.isNotEmpty)
      ? defaultCustomCategoryId
      : defaultCategory?.name;

  /// Lembretes (consumidos pelo serviço de notificações em passo futuro).
  final bool notifyFixedDue;
  final int fixedDueLeadDays; // 0 a 7
  final bool notifyCardDue;
  final int cardDueLeadDays; // 0 a 7

  /// Avisar quando a fatura passar deste % do limite do cartão (null = desligado).
  final int? cardLimitAlertPercent;
  final bool notifyGroupDebts;

  /// Antecedência (0 a 7 dias) a partir da qual o aviso de dívida em grupo
  /// no Dashboard não pode mais ser fechado até ser quitado.
  final int groupDebtLeadDays;

  /// Fração (0.5 a 1.0) usada pelo Dashboard para o alerta de comprometimento.
  double get commitmentAlertRatio => commitmentAlertPercent / 100.0;

  AppSettings copyWith({
    int? financialMonthStartDay,
    int? commitmentAlertPercent,
    int? monthlySavingsGoalInCents,
    bool clearSavingsGoal = false,
    int? forecastMonthsCount,
    bool? forecastIncludeFixed,
    bool? forecastIncludeInstallments,
    bool? autoAdvanceSettledMonth,
    String? defaultPaymentMethodId,
    bool clearDefaultPaymentMethod = false,
    ExpenseCategory? defaultCategory,
    bool clearDefaultCategory = false,
    String? defaultCustomCategoryId,
    bool clearDefaultCustomCategory = false,
    List<CustomExpenseCategory>? customCategories,
    ExpenseLocation? homeLocation,
    bool clearHomeLocation = false,
    SplitType? defaultSplitType,
    bool? notifyFixedDue,
    int? fixedDueLeadDays,
    bool? notifyCardDue,
    int? cardDueLeadDays,
    int? cardLimitAlertPercent,
    bool clearCardLimitAlert = false,
    bool? notifyGroupDebts,
    int? groupDebtLeadDays,
  }) {
    return AppSettings(
      financialMonthStartDay:
          financialMonthStartDay ?? this.financialMonthStartDay,
      commitmentAlertPercent:
          commitmentAlertPercent ?? this.commitmentAlertPercent,
      monthlySavingsGoalInCents: clearSavingsGoal
          ? null
          : (monthlySavingsGoalInCents ?? this.monthlySavingsGoalInCents),
      forecastMonthsCount: forecastMonthsCount ?? this.forecastMonthsCount,
      forecastIncludeFixed: forecastIncludeFixed ?? this.forecastIncludeFixed,
      forecastIncludeInstallments:
          forecastIncludeInstallments ?? this.forecastIncludeInstallments,
      autoAdvanceSettledMonth:
          autoAdvanceSettledMonth ?? this.autoAdvanceSettledMonth,
      defaultPaymentMethodId: clearDefaultPaymentMethod
          ? null
          : (defaultPaymentMethodId ?? this.defaultPaymentMethodId),
      defaultCategory: (clearDefaultCategory || defaultCustomCategoryId != null)
          ? null
          : (defaultCategory ?? this.defaultCategory),
      defaultCustomCategoryId:
          (clearDefaultCategory ||
              clearDefaultCustomCategory ||
              defaultCategory != null)
          ? null
          : (defaultCustomCategoryId ?? this.defaultCustomCategoryId),
      customCategories: customCategories ?? this.customCategories,
      homeLocation: clearHomeLocation
          ? null
          : (homeLocation ?? this.homeLocation),
      defaultSplitType: defaultSplitType ?? this.defaultSplitType,
      notifyFixedDue: notifyFixedDue ?? this.notifyFixedDue,
      fixedDueLeadDays: fixedDueLeadDays ?? this.fixedDueLeadDays,
      notifyCardDue: notifyCardDue ?? this.notifyCardDue,
      cardDueLeadDays: cardDueLeadDays ?? this.cardDueLeadDays,
      cardLimitAlertPercent: clearCardLimitAlert
          ? null
          : (cardLimitAlertPercent ?? this.cardLimitAlertPercent),
      notifyGroupDebts: notifyGroupDebts ?? this.notifyGroupDebts,
      groupDebtLeadDays: groupDebtLeadDays ?? this.groupDebtLeadDays,
    );
  }

  /// Lê o mapa `settings` do documento do usuário. Valores ausentes ou
  /// inválidos caem no padrão, então é seguro ler contas antigas.
  factory AppSettings.fromMap(Map<String, dynamic>? data) {
    if (data == null) return const AppSettings();

    int? intOf(String key) => (data[key] as num?)?.toInt();

    final forecast = intOf('forecastMonthsCount');
    final savings = intOf('monthlySavingsGoalInCents');
    final cardLimit = intOf('cardLimitAlertPercent');
    final rawCategory = data['defaultCategory'] as String?;
    final rawCustomCategoryId = (data['defaultCustomCategoryId'] as String?)
        ?.trim();
    final rawCustomList = data['customCategories'];
    final parsedCustomCategories = <CustomExpenseCategory>[];
    if (rawCustomList is List) {
      for (final item in rawCustomList) {
        if (item is Map) {
          final parsed = CustomExpenseCategory.fromMap(
            Map<String, dynamic>.from(item),
          );
          if (parsed.id.isNotEmpty && parsed.name.isNotEmpty) {
            parsedCustomCategories.add(parsed);
          }
        }
      }
    }

    return AppSettings(
      financialMonthStartDay: (intOf('financialMonthStartDay') ?? 1).clamp(
        1,
        28,
      ),
      commitmentAlertPercent: (intOf('commitmentAlertPercent') ?? 80).clamp(
        50,
        100,
      ),
      monthlySavingsGoalInCents: (savings != null && savings > 0)
          ? savings
          : null,
      forecastMonthsCount: forecastMonthsOptions.contains(forecast)
          ? forecast!
          : 6,
      forecastIncludeFixed: (data['forecastIncludeFixed'] as bool?) ?? true,
      forecastIncludeInstallments:
          (data['forecastIncludeInstallments'] as bool?) ?? true,
      autoAdvanceSettledMonth:
          (data['autoAdvanceSettledMonth'] as bool?) ?? true,
      defaultPaymentMethodId: data['defaultPaymentMethodId'] as String?,
      defaultCategory: rawCategory == null
          ? null
          : ExpenseCategory.fromString(rawCategory),
      defaultCustomCategoryId:
          (rawCustomCategoryId != null && rawCustomCategoryId.isNotEmpty)
          ? rawCustomCategoryId
          : null,
      customCategories: List.unmodifiable(parsedCustomCategories),
      homeLocation: data['homeLocation'] is Map
          ? ExpenseLocation.fromMap(
              Map<String, dynamic>.from(data['homeLocation'] as Map),
            )
          : null,
      defaultSplitType: SplitType.fromString(
        data['defaultSplitType'] as String?,
      ),
      notifyFixedDue: (data['notifyFixedDue'] as bool?) ?? false,
      fixedDueLeadDays: (intOf('fixedDueLeadDays') ?? 2).clamp(0, 7),
      notifyCardDue: (data['notifyCardDue'] as bool?) ?? false,
      cardDueLeadDays: (intOf('cardDueLeadDays') ?? 3).clamp(0, 7),
      cardLimitAlertPercent: (cardLimit != null && cardLimit > 0)
          ? cardLimit.clamp(50, 100)
          : null,
      notifyGroupDebts: (data['notifyGroupDebts'] as bool?) ?? false,
      groupDebtLeadDays: (intOf('groupDebtLeadDays') ?? 3).clamp(0, 7),
    );
  }

  /// Mapa gravado em `users/{uid}.settings` (valores já normalizados).
  Map<String, dynamic> toMap() {
    return {
      'financialMonthStartDay': financialMonthStartDay.clamp(1, 28),
      'commitmentAlertPercent': commitmentAlertPercent.clamp(50, 100),
      'monthlySavingsGoalInCents':
          (monthlySavingsGoalInCents != null && monthlySavingsGoalInCents! > 0)
          ? monthlySavingsGoalInCents
          : null,
      'forecastMonthsCount': forecastMonthsOptions.contains(forecastMonthsCount)
          ? forecastMonthsCount
          : 6,
      'forecastIncludeFixed': forecastIncludeFixed,
      'forecastIncludeInstallments': forecastIncludeInstallments,
      'autoAdvanceSettledMonth': autoAdvanceSettledMonth,
      'defaultPaymentMethodId': defaultPaymentMethodId,
      'defaultCategory': defaultCategory?.name,
      'defaultCustomCategoryId': defaultCustomCategoryId,
      'customCategories': customCategories.map((c) => c.toMap()).toList(),
      'homeLocation': homeLocation?.toMap(),
      'defaultSplitType': defaultSplitType.name,
      'notifyFixedDue': notifyFixedDue,
      'fixedDueLeadDays': fixedDueLeadDays.clamp(0, 7),
      'notifyCardDue': notifyCardDue,
      'cardDueLeadDays': cardDueLeadDays.clamp(0, 7),
      'cardLimitAlertPercent': cardLimitAlertPercent?.clamp(50, 100),
      'notifyGroupDebts': notifyGroupDebts,
      'groupDebtLeadDays': groupDebtLeadDays.clamp(0, 7),
    };
  }
}
