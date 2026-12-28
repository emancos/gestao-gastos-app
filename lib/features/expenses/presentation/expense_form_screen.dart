import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_address_sync_service.dart';
import '../../../core/location/location_providers.dart';
import '../../../core/location/location_service.dart';
import '../../../core/storage/receipt_processor.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../../core/storage/receipt_sync_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/duplicate_expense_detector.dart';
import '../../../core/utils/installment_calculator.dart';
import '../../../core/utils/split_calculator.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../groups/domain/group.dart';
import '../../payment_methods/domain/payment_method.dart';
import '../../payment_methods/presentation/group_payment_methods_screen.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';
import '../../settings/presentation/expense_categories_screen.dart';
import '../../settings/presentation/local_settings_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/custom_expense_category.dart';
import '../domain/expense.dart';
import '../domain/expense_location.dart';
import 'amount_calculator_sheet.dart';
import 'expense_category_ui.dart';
import 'expense_detail_screen.dart';
import 'expense_providers.dart';
import 'location_picker_sheet.dart';

/// Aplica as alterações de [editedCurrent] em todas as parcelas irmãs de uma
/// compra parcelada, ajustando a data de cada parcela relativamente à parcela
/// editada e preservando os anexos de recibo das demais parcelas.
List<Expense> buildEditedInstallmentSiblings({
  required Expense editedCurrent,
  required List<Expense> siblings,
}) {
  final baseNumber = editedCurrent.installmentNumber ?? 1;
  final updatedPurchaseTotal = editedCurrent.installmentTotal != null
      ? editedCurrent.totalAmountInCents * editedCurrent.installmentTotal!
      : editedCurrent.purchaseTotalInCents;

  return siblings.map((sibling) {
    if (sibling.id == editedCurrent.id) {
      return Expense(
        id: editedCurrent.id,
        groupId: editedCurrent.groupId,
        ownerId: editedCurrent.ownerId,
        title: editedCurrent.title,
        category: editedCurrent.category,
        customCategoryId: editedCurrent.customCategoryId,
        customCategoryName: editedCurrent.customCategoryName,
        customCategoryIconKey: editedCurrent.customCategoryIconKey,
        customCategoryColorKey: editedCurrent.customCategoryColorKey,
        totalAmountInCents: editedCurrent.totalAmountInCents,
        date: editedCurrent.date,
        purchaseDate: editedCurrent.purchaseDate ?? sibling.purchaseDate,
        paidByUserId: editedCurrent.paidByUserId,
        paymentMethodId: editedCurrent.paymentMethodId,
        paymentMethodName: editedCurrent.paymentMethodName,
        paymentMethodType: editedCurrent.paymentMethodType,
        paymentMethodOwnerId: editedCurrent.paymentMethodOwnerId,
        paymentMethodOwnerName: editedCurrent.paymentMethodOwnerName,
        installmentGroupId: editedCurrent.installmentGroupId,
        installmentNumber: editedCurrent.installmentNumber,
        installmentTotal: editedCurrent.installmentTotal,
        purchaseTotalInCents: updatedPurchaseTotal,
        splitType: editedCurrent.splitType,
        splits: editedCurrent.splits,
        notes: editedCurrent.notes,
        location: editedCurrent.location,
        receiptStorageKey: editedCurrent.receiptStorageKey,
        receiptFileName: editedCurrent.receiptFileName,
        receiptMimeType: editedCurrent.receiptMimeType,
        receiptLocalPath: editedCurrent.receiptLocalPath,
        receiptStatus: editedCurrent.receiptStatus,
        isPaid: editedCurrent.isPaid,
        paidAt: editedCurrent.paidAt,
        createdAt: sibling.createdAt,
      );
    }

    final monthDiff = (sibling.installmentNumber ?? baseNumber) - baseNumber;
    final shiftedDate = InstallmentCalculator.addMonthsClamped(
      editedCurrent.date,
      monthDiff,
    );

    return Expense(
      id: sibling.id,
      groupId: sibling.groupId,
      ownerId: sibling.ownerId,
      title: editedCurrent.title,
      category: editedCurrent.category,
      customCategoryId: editedCurrent.customCategoryId,
      customCategoryName: editedCurrent.customCategoryName,
      customCategoryIconKey: editedCurrent.customCategoryIconKey,
      customCategoryColorKey: editedCurrent.customCategoryColorKey,
      totalAmountInCents: editedCurrent.totalAmountInCents,
      date: shiftedDate,
      purchaseDate: editedCurrent.purchaseDate ?? sibling.purchaseDate,
      paidByUserId: editedCurrent.paidByUserId,
      paymentMethodId: editedCurrent.paymentMethodId,
      paymentMethodName: editedCurrent.paymentMethodName,
      paymentMethodType: editedCurrent.paymentMethodType,
      paymentMethodOwnerId: editedCurrent.paymentMethodOwnerId,
      paymentMethodOwnerName: editedCurrent.paymentMethodOwnerName,
      installmentGroupId: sibling.installmentGroupId,
      installmentNumber: sibling.installmentNumber,
      installmentTotal: sibling.installmentTotal,
      purchaseTotalInCents: updatedPurchaseTotal,
      splitType: editedCurrent.splitType,
      splits: editedCurrent.splits,
      notes: editedCurrent.notes,
      location: editedCurrent.location,
      // Preserva a nota fiscal original das demais parcelas.
      receiptStorageKey: sibling.receiptStorageKey,
      receiptFileName: sibling.receiptFileName,
      receiptMimeType: sibling.receiptMimeType,
      receiptLocalPath: sibling.receiptLocalPath,
      receiptStatus: sibling.receiptStatus,
      isPaid: sibling.isPaid,
      paidAt: sibling.paidAt,
      createdAt: sibling.createdAt,
    );
  }).toList();
}

class ExpenseFormArgs {
  const ExpenseFormArgs({this.group, this.existing});

  final Group? group;
  final Expense? existing;
}

class ExpenseFormScreen extends ConsumerStatefulWidget {
  const ExpenseFormScreen({super.key, this.group, this.existing});

  final Group? group;
  final Expense? existing;

  @override
  ConsumerState<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

class _ExpenseFormScreenState extends ConsumerState<ExpenseFormScreen> {
  final _formKey = GlobalKey<FormState>();

  /// Formato de data escolhido nas Configurações (padrão dd/MM/yyyy).
  DateFormat get _dateFormat =>
      DateFormat(ref.read(localSettingsProvider).dateFormat.pattern);

  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _notesController;
  late final TextEditingController _installmentsController;

  late ExpenseCategory _category;
  CustomExpenseCategory? _selectedCustomCategory;
  late DateTime _selectedDate;
  DateTime? _purchaseDate;
  bool _purchaseDateValidationError = false;
  String? _selectedPaymentMethodId;
  bool _userManuallyPickedDate = false;
  bool _appliedInitialCardDueDate = false;
  String? _autoDueDateCardName;

  String get _selectedCategoryKey =>
      _selectedCustomCategory?.id ?? _category.name;

  // Parcelamento (apenas na criação de nova compra)
  bool _isInstallment = false;
  int _installmentCount = 2;
  bool _inputByInstallmentValue = false;
  int _paidInstallmentsCount = 0;

  // Campos exclusivos de grupo
  late String _paidByUserId;
  late SplitType _splitType;
  late Set<String> _selectedParticipantIds;
  final Map<String, TextEditingController> _exactControllers = {};
  bool _exactSplitByInstallment = false;
  final Set<String> _manuallyEditedMemberIds = <String>{};
  bool _isAutoUpdatingExact = false;

  // Estado da nota fiscal no formulário
  PickedReceipt? _newPickedReceipt;
  bool _removeExistingReceipt = false;
  bool _isProcessingReceipt = false;
  bool _isSaving = false;

  // Estado da localização no formulário
  ExpenseLocation? _location;
  bool _isCapturingLocation = false;
  bool _locationValidationError = false;

  bool get _isGroup => widget.group != null;
  bool get _isEditing => widget.existing != null;
  bool get _hasExistingReceipt =>
      widget.existing?.hasReceipt == true && !_removeExistingReceipt;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final currentUserId = ref.read(authStateProvider).value?.uid ?? '';

    _titleController = TextEditingController(text: existing?.title ?? '');
    _amountController = TextEditingController(
      text: existing != null
          ? CurrencyUtils.formatCentsForInput(existing.totalAmountInCents)
          : '',
    );
    _notesController = TextEditingController(text: existing?.notes ?? '');
    _installmentsController = TextEditingController(text: '$_installmentCount');

    // Padrões das Configurações valem só para NOVAS despesas; ao editar,
    // prevalecem os valores da despesa existente.
    final defaults = ref.read(appSettingsProvider);

    if (existing != null) {
      _category = existing.category;
      if (existing.hasCustomCategory) {
        CustomExpenseCategory? matched;
        for (final item in defaults.customCategories) {
          if (item.id == existing.customCategoryId) {
            matched = item;
            break;
          }
        }
        _selectedCustomCategory =
            matched ??
            CustomExpenseCategory(
              id: existing.customCategoryId!,
              name: existing.categoryLabel,
              iconKey:
                  existing.customCategoryIconKey ??
                  CustomExpenseCategory.defaultIconKey,
              colorKey: existing.customCategoryColorKey,
            );
      }
    } else if (defaults.defaultCustomCategoryId != null) {
      CustomExpenseCategory? matched;
      for (final item in defaults.customCategories) {
        if (item.id == defaults.defaultCustomCategoryId) {
          matched = item;
          break;
        }
      }
      if (matched != null) {
        _category = ExpenseCategory.other;
        _selectedCustomCategory = matched;
      } else {
        _category = defaults.defaultCategory ?? ExpenseCategory.food;
      }
    } else {
      _category = defaults.defaultCategory ?? ExpenseCategory.food;
    }
    _selectedDate = existing?.date ?? DateTime.now();
    _purchaseDate = existing != null
        ? (existing.purchaseDate ?? existing.date)
        : null;
    _location = existing?.location;
    // A forma de pagamento padrão é pessoal; formas de grupo têm outros ids.
    _selectedPaymentMethodId =
        existing?.paymentMethodId ??
        (_isGroup ? null : defaults.defaultPaymentMethodId);
    _splitType =
        existing?.splitType ??
        (_isGroup ? defaults.defaultSplitType : SplitType.equal);

    if (_isGroup) {
      final members = widget.group!.sortedMembers;
      final memberIdSet = members.map((m) => m.id).toSet();

      if (existing != null && memberIdSet.contains(existing.paidByUserId)) {
        _paidByUserId = existing.paidByUserId;
      } else if (memberIdSet.contains(currentUserId)) {
        _paidByUserId = currentUserId;
      } else {
        _paidByUserId = members.isNotEmpty ? members.first.id : currentUserId;
      }

      if (existing != null && existing.splits.isNotEmpty) {
        _selectedParticipantIds = existing.splits.keys
            .where(memberIdSet.contains)
            .toSet();
      } else {
        _selectedParticipantIds = memberIdSet;
      }

      for (final member in members) {
        final initialCents = existing?.splits[member.id];
        _exactControllers[member.id] = TextEditingController(
          text: initialCents != null && initialCents > 0
              ? CurrencyUtils.formatCentsForInput(initialCents)
              : '',
        );
      }
    } else {
      _paidByUserId = currentUserId;
      _selectedParticipantIds = {currentUserId};
    }

    if (!_isEditing) {
      unawaited(_tryAutoCaptureCurrentLocation());
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    _installmentsController.dispose();
    for (final controller in _exactControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int get _rawInputCents =>
      CurrencyUtils.parseToCents(_amountController.text) ?? 0;

  bool get _isExactSplitPerInstallment =>
      _isGroup && !_isEditing && _isInstallment && _exactSplitByInstallment;

  int get _parsedInstallmentCents {
    if (_isEditing || !_isInstallment || _rawInputCents <= 0) return 0;
    if (_inputByInstallmentValue) return _rawInputCents;
    return (_rawInputCents / _installmentCount).round();
  }

  int get _parsedTotalCents {
    if (!_isEditing && _isInstallment && _inputByInstallmentValue) {
      return InstallmentCalculator.totalFromInstallmentAmount(
        installmentAmountInCents: _rawInputCents,
        installmentCount: _installmentCount,
      );
    }
    return _rawInputCents;
  }

  int get _exactSplitTargetCents =>
      _isExactSplitPerInstallment ? _parsedInstallmentCents : _parsedTotalCents;

  bool get _areAllExactControllersEmpty =>
      _exactControllers.values.every((c) => c.text.trim().isEmpty);

  void _applyEqualToExactControllers({bool clearLocks = false}) {
    if (clearLocks) {
      _manuallyEditedMemberIds.clear();
    }
    final target = _exactSplitTargetCents;
    if (target <= 0 || !_isGroup) return;

    final memberIds = widget.group!.sortedMembers.map((m) => m.id).toList();
    if (memberIds.isEmpty) return;

    final equalMap = SplitCalculator.calculateEqualSplit(
      totalAmountInCents: target,
      participantIds: memberIds,
    );

    _isAutoUpdatingExact = true;
    try {
      for (final entry in equalMap.entries) {
        _exactControllers[entry.key]?.text = CurrencyUtils.formatCentsForInput(
          entry.value,
        );
      }
    } finally {
      _isAutoUpdatingExact = false;
    }
  }

  void _convertExactControllersScale({required bool toPerInstallment}) {
    if (!_isGroup || _installmentCount < 2) return;
    if (_manuallyEditedMemberIds.isEmpty && _exactSplitTargetCents > 0) {
      _applyEqualToExactControllers();
      return;
    }
    _isAutoUpdatingExact = true;
    try {
      for (final controller in _exactControllers.values) {
        final raw = controller.text.trim();
        if (raw.isEmpty) continue;
        final cents = CurrencyUtils.parseToCents(raw);
        if (cents == null || cents <= 0) continue;
        final converted = toPerInstallment
            ? (cents / _installmentCount).round()
            : InstallmentCalculator.totalFromInstallmentAmount(
                installmentAmountInCents: cents,
                installmentCount: _installmentCount,
              );
        controller.text = CurrencyUtils.formatCentsForInput(converted);
      }
    } finally {
      _isAutoUpdatingExact = false;
    }
  }

  void _setInstallmentMode(bool enabled) {
    if (_isInstallment == enabled) return;
    final wasExactPerInstallment = _exactSplitByInstallment;
    setState(() {
      _isInstallment = enabled;
      if (!enabled) {
        _inputByInstallmentValue = false;
        _exactSplitByInstallment = false;
        _paidInstallmentsCount = 0;
        if (wasExactPerInstallment) {
          _convertExactControllersScale(toPerInstallment: false);
        }
      } else if (_isGroup && !_isEditing) {
        // Compras parceladas em grupo iniciam no modo "Valor da parcela"
        _inputByInstallmentValue = true;
        _exactSplitByInstallment = true;
      }
      if (_splitType == SplitType.exact &&
          _manuallyEditedMemberIds.isEmpty &&
          _exactSplitTargetCents > 0) {
        _applyEqualToExactControllers();
      }
    });
  }

  void _setExactSplitByInstallment(bool byInstallment) {
    if (_exactSplitByInstallment == byInstallment) return;
    setState(() {
      _exactSplitByInstallment = byInstallment;
      _convertExactControllersScale(toPerInstallment: byInstallment);
    });
  }

  void _onExactMemberChanged(String memberId, String rawValue) {
    if (_isAutoUpdatingExact || !_isGroup) return;
    final memberIds = widget.group!.sortedMembers.map((m) => m.id).toList();
    final target = _exactSplitTargetCents;

    if (target > 0 && memberIds.length >= 2) {
      final currentSplits = <String, int>{};
      for (final id in memberIds) {
        final text = id == memberId
            ? rawValue
            : (_exactControllers[id]?.text ?? '');
        currentSplits[id] = CurrencyUtils.parseToCents(text) ?? 0;
      }

      final rebalanced = SplitCalculator.rebalanceExactSplits(
        targetTotalCents: target,
        memberIds: memberIds,
        currentSplits: currentSplits,
        editedMemberId: memberId,
        lockedMemberIds: _manuallyEditedMemberIds,
      );

      if (memberIds.length >= 3) {
        _manuallyEditedMemberIds.add(memberId);
      }

      _isAutoUpdatingExact = true;
      try {
        for (final entry in rebalanced.entries) {
          if (entry.key == memberId) continue;
          final controller = _exactControllers[entry.key];
          if (controller == null) continue;
          final formatted = CurrencyUtils.formatCentsForInput(entry.value);
          if (controller.text != formatted) {
            controller.text = formatted;
          }
        }
      } finally {
        _isAutoUpdatingExact = false;
      }
    }

    setState(() {});
  }

  void _setInstallmentCount(int value) {
    final clamped = value.clamp(
      InstallmentCalculator.minInstallments,
      InstallmentCalculator.maxInstallments,
    );
    setState(() {
      _installmentCount = clamped;
      _installmentsController.text = '$clamped';
      if (_paidInstallmentsCount >= clamped) {
        _paidInstallmentsCount = clamped - 1;
      }
      if (_splitType == SplitType.exact &&
          _manuallyEditedMemberIds.isEmpty &&
          _exactSplitTargetCents > 0) {
        _applyEqualToExactControllers();
      }
    });
  }

  void _setPaidInstallmentsCount(int value) {
    final maxPaid = (_installmentCount - 1).clamp(0, 47);
    setState(() {
      _paidInstallmentsCount = value.clamp(0, maxPaid);
    });
  }

  void _setInputByInstallmentValue(bool byInstallment) {
    if (_inputByInstallmentValue == byInstallment) return;
    final currentRaw = _rawInputCents;
    setState(() {
      _inputByInstallmentValue = byInstallment;
      if (currentRaw > 0 && _installmentCount >= 2) {
        final converted = byInstallment
            ? (currentRaw / _installmentCount).round()
            : InstallmentCalculator.totalFromInstallmentAmount(
                installmentAmountInCents: currentRaw,
                installmentCount: _installmentCount,
              );
        _amountController.text = CurrencyUtils.formatCentsForInput(converted);
      }
      if (_isGroup && !_isEditing && _isInstallment) {
        if (_exactSplitByInstallment != byInstallment) {
          _exactSplitByInstallment = byInstallment;
          _convertExactControllersScale(toPerInstallment: byInstallment);
        } else if (_splitType == SplitType.exact &&
            _manuallyEditedMemberIds.isEmpty &&
            _exactSplitTargetCents > 0) {
          _applyEqualToExactControllers();
        }
      }
    });
  }

  Future<void> _openAmountCalculator() async {
    final currentRaw = _rawInputCents;
    final initialInstallment = _inputByInstallmentValue
        ? currentRaw
        : (_isInstallment && currentRaw > 0
              ? (currentRaw / _installmentCount).round()
              : null);

    final result = await showAmountCalculatorSheet(
      context,
      isInstallment: !_isEditing && _isInstallment,
      installmentCount: _installmentCount,
      initialInstallmentCents: initialInstallment,
      initialExpressionCents: currentRaw > 0 ? currentRaw : null,
    );
    if (result == null || !mounted) return;

    setState(() {
      if (result.fromInstallmentTab &&
          !_isEditing &&
          result.installmentCount != null) {
        _isInstallment = true;
        if (_isGroup) {
          _inputByInstallmentValue = true;
          _exactSplitByInstallment = true;
        }
        _installmentCount = result.installmentCount!.clamp(
          InstallmentCalculator.minInstallments,
          InstallmentCalculator.maxInstallments,
        );
        _installmentsController.text = '$_installmentCount';
        if (_paidInstallmentsCount >= _installmentCount) {
          _paidInstallmentsCount = _installmentCount - 1;
        }
      }

      final valueToFill =
          (!_isEditing &&
              _isInstallment &&
              _inputByInstallmentValue &&
              result.installmentAmountInCents != null)
          ? result.installmentAmountInCents!
          : (!_isEditing && _isInstallment && _inputByInstallmentValue)
          ? (result.totalAmountInCents / _installmentCount).round()
          : result.totalAmountInCents;

      _amountController.text = CurrencyUtils.formatCentsForInput(valueToFill);
      if (_splitType == SplitType.exact &&
          _manuallyEditedMemberIds.isEmpty &&
          _exactSplitTargetCents > 0) {
        _applyEqualToExactControllers();
      }
    });
  }

  void _fillExactEqually() {
    if (_exactSplitTargetCents <= 0 || !_isGroup) return;
    setState(() {
      _applyEqualToExactControllers(clearLocks: true);
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      locale: const Locale('pt', 'BR'),
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _userManuallyPickedDate = true;
        _autoDueDateCardName = null;
      });
    }
  }

  Future<void> _pickPurchaseDate(PaymentMethod? selectedMethod) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      locale: const Locale('pt', 'BR'),
      initialDate: _purchaseDate ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null) return;
    _setPurchaseDate(picked, selectedMethod);
  }

  void _setPurchaseDate(DateTime pickedDate, PaymentMethod? selectedMethod) {
    final now = DateTime.now();
    final isToday =
        pickedDate.year == now.year &&
        pickedDate.month == now.month &&
        pickedDate.day == now.day;
    final normalized = isToday
        ? DateTime(
            pickedDate.year,
            pickedDate.month,
            pickedDate.day,
            now.hour,
            now.minute,
          )
        : DateTime(pickedDate.year, pickedDate.month, pickedDate.day, 12);

    setState(() {
      _purchaseDate = normalized;
      _purchaseDateValidationError = false;
      if (selectedMethod?.type == PaymentMethodType.creditCard) {
        _applyCardDueDateIfApplicable(selectedMethod);
      } else if (!_userManuallyPickedDate) {
        _selectedDate = DateTime(
          pickedDate.year,
          pickedDate.month,
          pickedDate.day,
        );
        _autoDueDateCardName = null;
      }
    });
  }

  void _applyCardDueDateIfApplicable(PaymentMethod? method) {
    if (_isEditing || _userManuallyPickedDate) return;
    final referenceDate = _purchaseDate ?? DateTime.now();
    final dueDate = method?.nextDueDateForPurchase(referenceDate);
    if (dueDate == null) {
      if (_autoDueDateCardName != null) {
        _selectedDate = _purchaseDate ?? DateTime.now();
        _autoDueDateCardName = null;
      }
      return;
    }
    _selectedDate = dueDate;
    _autoDueDateCardName = method!.name;
  }

  Future<void> _pickReceipt(
    Future<PickedReceipt?> Function(ReceiptProcessor processor) action,
  ) async {
    setState(() => _isProcessingReceipt = true);
    try {
      final processor = ref.read(receiptProcessorProvider);
      final picked = await action(processor);
      if (picked != null && mounted) {
        setState(() {
          _newPickedReceipt = picked;
          _removeExistingReceipt = false;
        });
      }
    } on ReceiptProcessingException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError('Erro ao anexar nota fiscal: $e');
    } finally {
      if (mounted) setState(() => _isProcessingReceipt = false);
    }
  }

  Future<void> _tryAutoCaptureCurrentLocation() async {
    try {
      final loc = await ref
          .read(locationServiceProvider)
          .getCurrentLocation(requestPermissionIfNeeded: false);
      if (mounted && _location == null) {
        setState(() {
          _location = loc;
          _locationValidationError = false;
        });
      }
    } catch (_) {
      // Silencioso na abertura: se permissão não foi concedida ainda ou GPS
      // está desligado, o usuário pode acionar manualmente quando quiser.
    }
  }

  Future<void> _captureCurrentLocation() async {
    setState(() => _isCapturingLocation = true);
    try {
      final loc = await ref
          .read(locationServiceProvider)
          .getCurrentLocation(requestPermissionIfNeeded: true);
      if (mounted) {
        setState(() {
          _location = loc;
          _locationValidationError = false;
        });
      }
    } on LocationException catch (e) {
      _showError(e.message);
    } catch (_) {
      _showError('Não foi possível obter sua posição atual.');
    } finally {
      if (mounted) setState(() => _isCapturingLocation = false);
    }
  }

  Future<void> _openLocationPicker() async {
    final picked = await showLocationPickerSheet(
      context,
      initialLocation: _location,
    );
    if (picked != null && mounted) {
      setState(() {
        _location = picked;
        _locationValidationError = false;
      });
    }
  }

  Future<void> _useHomeLocationForOnlinePurchase() async {
    final home = ref.read(appSettingsProvider).homeLocation;
    if (home != null) {
      setState(() {
        _location = home.copyWith(
          name: home.hasName ? home.name : 'Compra online (Casa)',
        );
        _locationValidationError = false;
      });
      return;
    }

    final picked = await showLocationPickerSheet(
      context,
      title: 'Definir endereço de casa',
      showHomeShortcut: false,
    );
    if (picked == null || !mounted) return;

    ref
        .read(appSettingsControllerProvider.notifier)
        .update((s) => s.copyWith(homeLocation: picked));

    setState(() {
      _location = picked.copyWith(
        name: picked.hasName ? picked.name : 'Compra online (Casa)',
      );
      _locationValidationError = false;
    });
  }

  bool _isLocationRequiredFor(PaymentMethod? selectedMethod) {
    // Localização é obrigatória para todas as despesas (individuais e em grupo).
    return true;
  }

  Future<void> _quickAddCategory() async {
    final created = await showCustomCategoryFormSheet(context);
    if (created != null && mounted) {
      setState(() {
        _category = ExpenseCategory.other;
        _selectedCustomCategory = created;
      });
    }
  }

  Future<void> _quickAddGroupPaymentMethod() async {
    if (!_isGroup) return;
    final createdId = await showGroupPaymentMethodFormSheet(
      context,
      group: widget.group!,
      initialOwnerMemberId: _paidByUserId,
    );
    if (createdId != null && mounted) {
      setState(() => _selectedPaymentMethodId = createdId);
    }
  }

  /// Ordena as formas do grupo priorizando as do pagante atual, depois compartilhadas.
  List<PaymentMethod> _sortGroupMethods(List<PaymentMethod> methods) {
    final sorted = [...methods];
    int rank(PaymentMethod m) {
      if (m.ownerMemberId == _paidByUserId) return 0;
      if (m.ownerMemberId == null) return 1;
      return 2;
    }

    sorted.sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return sorted;
  }

  String _formatPaymentMethodLabel(PaymentMethod method) {
    if (!_isGroup) {
      return '${method.name} (${method.type.label})';
    }
    final ownerSuffix = method.ownerMemberId != null
        ? widget.group!.memberName(method.ownerMemberId!)
        : 'Grupo';
    return '${method.name} (${method.type.label} • $ownerSuffix)';
  }

  /// Tenta montar os splits exatos **por parcela** (quando o usuário divide
  /// pelo valor da parcela em compras parceladas de grupo).
  Map<String, int>? _tryParsePerInstallmentExactSplits() {
    if (!_isExactSplitPerInstallment || _splitType != SplitType.exact) {
      return null;
    }
    final targetInstallmentCents = _parsedInstallmentCents;
    if (targetInstallmentCents <= 0) return null;
    try {
      final exactMap = <String, int>{};
      for (final entry in _exactControllers.entries) {
        final raw = entry.value.text.trim();
        if (raw.isEmpty) continue;
        final parsed = CurrencyUtils.parseToCents(raw);
        if (parsed == null) return null;
        exactMap[entry.key] = parsed;
      }
      return SplitCalculator.validateExactSplit(
        totalAmountInCents: targetInstallmentCents,
        exactSplitsInCents: exactMap,
      );
    } on SplitValidationException {
      return null;
    }
  }

  /// Tenta montar os splits atuais sem lançar exceção (para prévia do parcelamento).
  Map<String, int>? _tryComputeCurrentSplits(int totalCents) {
    if (totalCents <= 0) return null;

    if (!_isGroup) {
      final uid = ref.read(authStateProvider).value?.uid ?? '';
      return uid.isNotEmpty ? {uid: totalCents} : null;
    }

    try {
      if (_splitType == SplitType.equal) {
        return SplitCalculator.calculateEqualSplit(
          totalAmountInCents: totalCents,
          participantIds: _selectedParticipantIds.toList(),
        );
      } else if (_isExactSplitPerInstallment) {
        final perInstallment = _tryParsePerInstallmentExactSplits();
        if (perInstallment == null) return null;
        return {
          for (final entry in perInstallment.entries)
            entry.key: InstallmentCalculator.totalFromInstallmentAmount(
              installmentAmountInCents: entry.value,
              installmentCount: _installmentCount,
            ),
        };
      } else {
        final exactMap = <String, int>{};
        for (final entry in _exactControllers.entries) {
          final raw = entry.value.text.trim();
          if (raw.isEmpty) continue;
          final parsed = CurrencyUtils.parseToCents(raw);
          if (parsed == null) return null;
          exactMap[entry.key] = parsed;
        }
        return SplitCalculator.validateExactSplit(
          totalAmountInCents: totalCents,
          exactSplitsInCents: exactMap,
        );
      }
    } on SplitValidationException {
      return null;
    }
  }

  Future<String?> _showDuplicateWarningDialog(DuplicateExpenseMatch match) {
    final existing = match.existingExpense;
    final existingDate = existing.purchaseDate ?? existing.date;
    final displayAmount =
        existing.isInstallment && existing.purchaseTotalInCents != null
        ? '${CurrencyUtils.formatCents(existing.purchaseTotalInCents!)} (${existing.installmentTotal}x)'
        : CurrencyUtils.formatCents(existing.totalAmountInCents);

    return showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          icon: Icon(
            Icons.warning_amber_rounded,
            color: theme.colorScheme.error,
            size: 30,
          ),
          title: const Text('Possível despesa duplicada'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Encontramos uma despesa muito parecida já cadastrada${_isGroup ? ' neste grupo' : ''}:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        existing.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        displayAmount,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: theme.colorScheme.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          _dateFormat.format(existingDate),
                          if (existing.paymentMethodName != null)
                            existing.paymentMethodName!,
                          if (_isGroup)
                            'Pago por ${widget.group!.memberName(existing.paidByUserId)}',
                        ].join(' • '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (existing.hasLocation) ...[
                        const SizedBox(height: 3),
                        Text(
                          existing.location!.displayTitle,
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
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final reason in match.reasons)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.secondaryContainer,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          reason,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'cancel'),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'view'),
              child: const Text('Ver despesa existente'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'save'),
              child: const Text('Salvar mesmo assim'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _save(List<PaymentMethod> availableMethods) async {
    if (_isSaving) return;
    final formValid = _formKey.currentState!.validate();

    PaymentMethod? selectedMethod;
    for (final m in availableMethods) {
      if (m.id == _selectedPaymentMethodId) {
        selectedMethod = m;
        break;
      }
    }

    final missingPurchaseDate = _purchaseDate == null;
    final missingLocation = _isLocationRequiredFor(selectedMethod) && _location == null;
    if (missingLocation != _locationValidationError ||
        missingPurchaseDate != _purchaseDateValidationError) {
      setState(() {
        _locationValidationError = missingLocation;
        _purchaseDateValidationError = missingPurchaseDate;
      });
    }

    if (!formValid) {
      if (selectedMethod == null) {
        _showError('Selecione uma forma de pagamento obrigatória.');
      } else if (missingPurchaseDate) {
        _showError(
          selectedMethod.type == PaymentMethodType.creditCard
              ? 'Informe a data da compra.'
              : 'Informe a data do pagamento.',
        );
      } else if (missingLocation) {
        _showError('Preencha os campos obrigatórios destacados em vermelho.');
      }
      return;
    }

    final currentUser = ref.read(authStateProvider).value;
    final appUser = ref.read(currentAppUserProvider).value;
    if (currentUser == null) return;

    final totalCents = _parsedTotalCents;
    if (totalCents <= 0) {
      _showError('Informe um valor total maior que zero.');
      return;
    }

    if (selectedMethod == null) {
      _showError('Selecione uma forma de pagamento.');
      return;
    }

    if (missingPurchaseDate) {
      setState(() => _purchaseDateValidationError = true);
      _showError(
        selectedMethod.type == PaymentMethodType.creditCard
            ? 'Informe a data da compra.'
            : 'Informe a data do pagamento.',
      );
      return;
    }

    if (missingLocation) {
      setState(() => _locationValidationError = true);
      _showError(
        'A localização é obrigatória. Use sua posição atual (GPS), Casa ou pesquise no mapa.',
      );
      return;
    }

    // Verificação anti-duplicata (Estratégias 3 + 4, sensibilidade 80 pts)
    if (!_isEditing) {
      final existingList = _isGroup
          ? (ref.read(groupExpensesProvider(widget.group!.id)).value ??
                const <Expense>[])
          : (ref.read(personalExpensesProvider).value ?? const <Expense>[]);

      final parsedCount = _isInstallment
          ? (int.tryParse(_installmentsController.text.trim()) ??
                _installmentCount)
          : null;

      final matches = DuplicateExpenseDetector.findPotentialDuplicates(
        candidate: DuplicateExpenseCandidate(
          totalAmountInCents: totalCents,
          purchaseDate: _purchaseDate!,
          categoryKey: _selectedCategoryKey,
          paymentMethodId: selectedMethod.id,
          location: _location,
          isInstallment: _isInstallment,
          installmentTotal: parsedCount,
          isGroup: _isGroup,
          paidByUserId: _isGroup ? _paidByUserId : currentUser.uid,
        ),
        existingExpenses: existingList,
        threshold: DuplicateExpenseDetector.defaultThreshold,
      );

      if (matches.isNotEmpty) {
        final action = await _showDuplicateWarningDialog(matches.first);
        if (!mounted) return;
        if (action == 'view') {
          unawaited(
            context.push(
              '/expense-detail',
              extra: ExpenseDetailArgs(
                expense: matches.first.existingExpense,
                group: widget.group,
              ),
            ),
          );
          return;
        }
        if (action != 'save') return;
      }
    }

    setState(() => _isSaving = true);
    try {
      await _persistExpense(
        availableMethods: availableMethods,
        selectedMethod: selectedMethod,
        currentUserId: currentUser.uid,
        currentUserName: appUser?.name ?? currentUser.displayName ?? 'Você',
        totalCents: totalCents,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _persistExpense({
    required List<PaymentMethod> availableMethods,
    required PaymentMethod selectedMethod,
    required String currentUserId,
    required String currentUserName,
    required int totalCents,
  }) async {
    Map<String, int> computedSplits;
    Map<String, int>? perInstallmentExactSplits;
    try {
      if (!_isGroup) {
        computedSplits = {currentUserId: totalCents};
      } else if (_splitType == SplitType.equal) {
        computedSplits = SplitCalculator.calculateEqualSplit(
          totalAmountInCents: totalCents,
          participantIds: _selectedParticipantIds.toList(),
        );
      } else {
        final exactMap = <String, int>{};
        for (final entry in _exactControllers.entries) {
          final raw = entry.value.text.trim();
          if (raw.isEmpty) continue;
          final parsed = CurrencyUtils.parseToCents(raw);
          if (parsed == null) {
            final name = widget.group!.memberName(entry.key);
            throw SplitValidationException(
              'Valor inválido informado para $name.',
            );
          }
          exactMap[entry.key] = parsed;
        }
        if (_isExactSplitPerInstallment) {
          final targetInstallmentCents = _parsedInstallmentCents;
          perInstallmentExactSplits = SplitCalculator.validateExactSplit(
            totalAmountInCents: targetInstallmentCents,
            exactSplitsInCents: exactMap,
          );
          final parsedCount =
              int.tryParse(_installmentsController.text.trim()) ??
              _installmentCount;
          computedSplits = {
            for (final entry in perInstallmentExactSplits.entries)
              entry.key: InstallmentCalculator.totalFromInstallmentAmount(
                installmentAmountInCents: entry.value,
                installmentCount: parsedCount,
              ),
          };
        } else {
          computedSplits = SplitCalculator.validateExactSplit(
            totalAmountInCents: totalCents,
            exactSplitsInCents: exactMap,
          );
        }
      }
    } on SplitValidationException catch (e) {
      _showError(e.message);
      return;
    }

    final String? methodOwnerId;
    final String? methodOwnerName;
    if (_isGroup) {
      methodOwnerId = selectedMethod.ownerMemberId;
      methodOwnerName = selectedMethod.ownerMemberId != null
          ? widget.group!.memberName(selectedMethod.ownerMemberId!)
          : 'Grupo';
    } else {
      methodOwnerId = currentUserId;
      methodOwnerName = currentUserName;
    }

    final expenseRepo = ref.read(expenseRepositoryProvider);
    final syncService = ref.read(receiptSyncServiceProvider);
    final processor = ref.read(receiptProcessorProvider);
    final ownerId = widget.existing?.ownerId ?? currentUserId;

    // ── Fluxo 1: Nova compra PARCELADA (gera N parcelas vinculadas) ──
    if (!_isEditing && _isInstallment) {
      final parsedCount =
          int.tryParse(_installmentsController.text.trim()) ??
          _installmentCount;

      List<InstallmentPlanItem> plan;
      try {
        if (perInstallmentExactSplits != null) {
          plan = InstallmentCalculator.generatePlanFromPerInstallmentSplits(
            perInstallmentSplits: perInstallmentExactSplits,
            installmentCount: parsedCount,
            paidInstallmentsCount: _paidInstallmentsCount,
            firstDate: _selectedDate,
          );
        } else {
          plan = InstallmentCalculator.generatePlan(
            totalAmountInCents: totalCents,
            installmentCount: parsedCount,
            paidInstallmentsCount: _paidInstallmentsCount,
            firstDate: _selectedDate,
            totalSplits: computedSplits,
          );
        }
      } on InstallmentValidationException catch (e) {
        _showError(e.message);
        return;
      }

      final effectivePurchaseTotalCents = perInstallmentExactSplits != null
          ? perInstallmentExactSplits.values.fold<int>(0, (a, b) => a + b) *
                parsedCount
          : totalCents;

      final installmentGroupId = expenseRepo.generateExpenseId();
      final expensesToSave = <Expense>[];
      PendingReceiptUpload? firstInstallmentUpload;

      for (var i = 0; i < plan.length; i++) {
        final item = plan[i];
        final expenseId = expenseRepo.generateExpenseId();

        String? receiptStorageKey;
        String? receiptFileName;
        String? receiptMimeType;
        String? receiptLocalPath;
        String receiptStatus = 'none';

        // Vincula a nota fiscal à 1ª parcela
        if (i == 0 && _newPickedReceipt != null) {
          receiptStorageKey = processor.buildStorageKey(
            ownerId: ownerId,
            expenseId: expenseId,
            groupId: widget.group?.id,
            mimeType: _newPickedReceipt!.mimeType,
          );
          receiptFileName = _newPickedReceipt!.fileName;
          receiptMimeType = _newPickedReceipt!.mimeType;
          receiptLocalPath = _newPickedReceipt!.localPath;
          receiptStatus = 'pending_upload';

          firstInstallmentUpload = PendingReceiptUpload(
            expenseId: expenseId,
            ownerId: ownerId,
            groupId: widget.group?.id,
            storageKey: receiptStorageKey,
            localPath: receiptLocalPath,
            mimeType: receiptMimeType,
          );
        }

        expensesToSave.add(
          Expense(
            id: expenseId,
            groupId: widget.group?.id,
            ownerId: ownerId,
            title: _titleController.text.trim(),
            category: _category,
            customCategoryId: _selectedCustomCategory?.id,
            customCategoryName: _selectedCustomCategory?.name,
            customCategoryIconKey: _selectedCustomCategory?.iconKey,
            customCategoryColorKey: _selectedCustomCategory?.colorKey,
            totalAmountInCents: item.amountInCents,
            date: item.dueDate,
            purchaseDate: _purchaseDate,
            paidByUserId: _isGroup ? _paidByUserId : currentUserId,
            paymentMethodId: selectedMethod.id,
            paymentMethodName: selectedMethod.name,
            paymentMethodType: selectedMethod.type.name,
            paymentMethodOwnerId: methodOwnerId,
            paymentMethodOwnerName: methodOwnerName,
            installmentGroupId: installmentGroupId,
            installmentNumber: item.installmentNumber,
            installmentTotal: item.installmentTotal,
            purchaseTotalInCents: effectivePurchaseTotalCents,
            splitType: _isGroup ? _splitType : SplitType.equal,
            splits: item.splits,
            notes: _notesController.text.trim(),
            location: _location,
            receiptStorageKey: receiptStorageKey,
            receiptFileName: receiptFileName,
            receiptMimeType: receiptMimeType,
            receiptLocalPath: receiptLocalPath,
            receiptStatus: receiptStatus,
          ),
        );
      }

      expenseRepo.saveInstallmentExpenses(expenses: expensesToSave);

      if (_location != null &&
          _location!.isAddressPending &&
          _location!.hasCoordinates) {
        final locationSync = ref.read(locationAddressSyncServiceProvider);
        for (final exp in expensesToSave) {
          unawaited(
            locationSync.enqueue(
              PendingLocationResolution(
                expenseId: exp.id,
                ownerId: ownerId,
                groupId: widget.group?.id,
                latitude: _location!.latitude!,
                longitude: _location!.longitude!,
                customName: _location!.name,
              ),
            ),
          );
        }
      }

      if (firstInstallmentUpload != null) {
        if (kIsWeb && _newPickedReceipt?.bytes != null) {
          unawaited(
            _uploadReceiptBytesOnWeb(
              expenseId: firstInstallmentUpload.expenseId,
              ownerId: ownerId,
              groupId: widget.group?.id,
              storageKey: firstInstallmentUpload.storageKey,
              bytes: _newPickedReceipt!.bytes!,
              mimeType: firstInstallmentUpload.mimeType,
            ),
          );
        } else {
          unawaited(syncService.enqueueUpload(firstInstallmentUpload));
        }
      }

      Navigator.pop(context);
      return;
    }

    // ── Fluxo 2: Compra à vista ou edição de lançamento existente ──
    final expenseId = _isEditing
        ? widget.existing!.id
        : expenseRepo.generateExpenseId();

    String? receiptStorageKey = widget.existing?.receiptStorageKey;
    String? receiptFileName = widget.existing?.receiptFileName;
    String? receiptMimeType = widget.existing?.receiptMimeType;
    String? receiptLocalPath = widget.existing?.receiptLocalPath;
    String receiptStatus = widget.existing?.receiptStatus ?? 'none';

    final oldStorageKeyToDelete = widget.existing?.receiptStorageKey;

    if (_newPickedReceipt != null) {
      if (oldStorageKeyToDelete != null && oldStorageKeyToDelete.isNotEmpty) {
        unawaited(syncService.enqueueDelete(oldStorageKeyToDelete));
      }

      receiptStorageKey = processor.buildStorageKey(
        ownerId: ownerId,
        expenseId: expenseId,
        groupId: widget.group?.id,
        mimeType: _newPickedReceipt!.mimeType,
      );
      receiptFileName = _newPickedReceipt!.fileName;
      receiptMimeType = _newPickedReceipt!.mimeType;
      receiptLocalPath = _newPickedReceipt!.localPath;
      receiptStatus = 'pending_upload';
    } else if (_removeExistingReceipt) {
      if (oldStorageKeyToDelete != null && oldStorageKeyToDelete.isNotEmpty) {
        unawaited(syncService.enqueueDelete(oldStorageKeyToDelete));
      }
      receiptStorageKey = null;
      receiptFileName = null;
      receiptMimeType = null;
      receiptLocalPath = null;
      receiptStatus = 'none';
    }

    final isPaid = _isEditing
        ? widget.existing!.isPaid
        : Expense.defaultPaidForPaymentMethod(
            paymentMethodType: selectedMethod.type.name,
            isInstallment: false,
          );
    final paidAt = _isEditing
        ? widget.existing!.paidAt
        : (isPaid ? DateTime.now() : null);

    final expense = Expense(
      id: expenseId,
      groupId: widget.group?.id,
      ownerId: ownerId,
      title: _titleController.text.trim(),
      category: _category,
      customCategoryId: _selectedCustomCategory?.id,
      customCategoryName: _selectedCustomCategory?.name,
      customCategoryIconKey: _selectedCustomCategory?.iconKey,
      customCategoryColorKey: _selectedCustomCategory?.colorKey,
      totalAmountInCents: totalCents,
      date: _selectedDate,
      purchaseDate: _purchaseDate,
      paidByUserId: _isGroup ? _paidByUserId : currentUserId,
      paymentMethodId: selectedMethod.id,
      paymentMethodName: selectedMethod.name,
      paymentMethodType: selectedMethod.type.name,
      paymentMethodOwnerId: methodOwnerId,
      paymentMethodOwnerName: methodOwnerName,
      installmentGroupId: widget.existing?.installmentGroupId,
      installmentNumber: widget.existing?.installmentNumber,
      installmentTotal: widget.existing?.installmentTotal,
      purchaseTotalInCents: widget.existing?.purchaseTotalInCents,
      splitType: _isGroup ? _splitType : SplitType.equal,
      splits: computedSplits,
      notes: _notesController.text.trim(),
      location: _location,
      receiptStorageKey: receiptStorageKey,
      receiptFileName: receiptFileName,
      receiptMimeType: receiptMimeType,
      receiptLocalPath: receiptLocalPath,
      receiptStatus: receiptStatus,
      isPaid: isPaid,
      paidAt: paidAt,
    );

    // Se está editando uma compra parcelada com outras parcelas vinculadas,
    // pergunta se aplica só nesta parcela ou em todas (mesmo padrão da exclusão).
    var applyToAllInstallments = false;
    List<Expense> siblingInstallments = const [];
    if (_isEditing &&
        widget.existing!.isInstallment &&
        widget.existing!.installmentGroupId != null) {
      final allExpenses = _isGroup
          ? (ref.read(groupExpensesProvider(widget.group!.id)).value ??
                const <Expense>[])
          : (ref.read(personalExpensesProvider).value ?? const <Expense>[]);

      siblingInstallments = allExpenses
          .where(
            (e) => e.installmentGroupId == widget.existing!.installmentGroupId,
          )
          .toList();

      if (siblingInstallments.length > 1) {
        final choice = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Editar compra parcelada'),
            content: Text(
              '"${widget.existing!.title}" (${widget.existing!.installmentLabel}) faz parte de uma compra parcelada.\n\n'
              'Deseja aplicar as alterações só nesta parcela ou em todas as ${siblingInstallments.length} parcelas?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, 'single'),
                child: const Text('Só esta parcela'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, 'all'),
                child: Text('Todas (${siblingInstallments.length})'),
              ),
            ],
          ),
        );

        if (choice == null || !mounted) return;
        applyToAllInstallments = choice == 'all';
      }
    }

    if (applyToAllInstallments) {
      final updatedSiblings = buildEditedInstallmentSiblings(
        editedCurrent: expense,
        siblings: siblingInstallments,
      );
      expenseRepo.updateExpensesBatch(expenses: updatedSiblings);

      if (_location != null &&
          _location!.isAddressPending &&
          _location!.hasCoordinates) {
        final locationSync = ref.read(locationAddressSyncServiceProvider);
        for (final sibling in updatedSiblings) {
          unawaited(
            locationSync.enqueue(
              PendingLocationResolution(
                expenseId: sibling.id,
                ownerId: sibling.ownerId,
                groupId: sibling.groupId,
                latitude: _location!.latitude!,
                longitude: _location!.longitude!,
                customName: _location!.name,
              ),
            ),
          );
        }
      }
    } else {
      expenseRepo.saveExpense(expense: expense, isNew: !_isEditing);

      if (_location != null &&
          _location!.isAddressPending &&
          _location!.hasCoordinates) {
        unawaited(
          ref
              .read(locationAddressSyncServiceProvider)
              .enqueue(
                PendingLocationResolution(
                  expenseId: expenseId,
                  ownerId: ownerId,
                  groupId: widget.group?.id,
                  latitude: _location!.latitude!,
                  longitude: _location!.longitude!,
                  customName: _location!.name,
                ),
              ),
        );
      }
    }

    if (_newPickedReceipt != null && receiptStorageKey != null) {
      if (kIsWeb && _newPickedReceipt!.bytes != null) {
        unawaited(
          _uploadReceiptBytesOnWeb(
            expenseId: expenseId,
            ownerId: ownerId,
            groupId: widget.group?.id,
            storageKey: receiptStorageKey,
            bytes: _newPickedReceipt!.bytes!,
            mimeType: _newPickedReceipt!.mimeType,
          ),
        );
      } else {
        unawaited(
          syncService.enqueueUpload(
            PendingReceiptUpload(
              expenseId: expenseId,
              ownerId: ownerId,
              groupId: widget.group?.id,
              storageKey: receiptStorageKey,
              localPath: _newPickedReceipt!.localPath,
              mimeType: _newPickedReceipt!.mimeType,
            ),
          ),
        );
      }
    }

    Navigator.pop(context);
  }

  Future<void> _uploadReceiptBytesOnWeb({
    required String expenseId,
    required String ownerId,
    required String? groupId,
    required String storageKey,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final gateway = ref.read(ociGatewayServiceProvider);
    final repo = ref.read(expenseRepositoryProvider);
    try {
      await gateway.uploadBytes(
        storageKey: storageKey,
        bytes: bytes,
        mimeType: mimeType,
      );
      repo.updateReceiptStatus(
        expenseId: expenseId,
        ownerId: ownerId,
        groupId: groupId,
        status: 'synced',
      );
    } catch (_) {
      repo.updateReceiptStatus(
        expenseId: expenseId,
        ownerId: ownerId,
        groupId: groupId,
        status: 'upload_error',
      );
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();

    final rawPaymentMethods = _isGroup
        ? (ref.watch(groupPaymentMethodsProvider(widget.group!.id)).value ??
              const <PaymentMethod>[])
        : (ref.watch(paymentMethodsProvider).value ?? const <PaymentMethod>[]);

    final paymentMethods = _isGroup
        ? _sortGroupMethods(rawPaymentMethods)
        : rawPaymentMethods;

    final validPaymentMethodId =
        paymentMethods.any((m) => m.id == _selectedPaymentMethodId)
        ? _selectedPaymentMethodId
        : null;

    PaymentMethod? selectedPaymentMethod;
    for (final m in paymentMethods) {
      if (m.id == validPaymentMethodId) {
        selectedPaymentMethod = m;
        break;
      }
    }

    // Ao abrir uma nova despesa com cartão padrão já configurado (com dia de
    // fechamento e vencimento), aplica automaticamente a data de vencimento uma vez.
    if (!_isEditing &&
        !_appliedInitialCardDueDate &&
        !_userManuallyPickedDate &&
        selectedPaymentMethod != null) {
      _appliedInitialCardDueDate = true;
      final dueDate = selectedPaymentMethod.nextDueDateForPurchase(
        DateTime.now(),
      );
      if (dueDate != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _userManuallyPickedDate) return;
          setState(() {
            _selectedDate = dueDate;
            _autoDueDateCardName = selectedPaymentMethod!.name;
          });
        });
      }
    }
    final isLocationRequired = _isLocationRequiredFor(selectedPaymentMethod);

    final baseCategoryOptions = ref.watch(expenseCategoryOptionsProvider);
    final categoryOptions = <ExpenseCategoryOption>[
      ...baseCategoryOptions,
      if (_selectedCustomCategory != null &&
          !baseCategoryOptions.any((o) => o.key == _selectedCustomCategory!.id))
        ExpenseCategoryOption.custom(_selectedCustomCategory!),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? 'Editar despesa'
              : _isGroup
              ? 'Nova despesa · ${widget.group!.name}'
              : 'Nova despesa',
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
              children: [
                if (_isEditing && widget.existing!.isInstallment) ...[
                  Card(
                    color: theme.colorScheme.secondaryContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_month_outlined,
                            color: theme.colorScheme.onSecondaryContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Editando parcela ${widget.existing!.installmentLabel}'
                              '${widget.existing!.purchaseTotalInCents != null ? ' (compra total de ${CurrencyUtils.formatCents(widget.existing!.purchaseTotalInCents!)})' : ''}.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSecondaryContainer,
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

                // ── Hero Card: Valor Total * + À vista / Parcelado ──
                Container(
                  decoration: BoxDecoration(
                    gradient: AppTheme.heroGradient(theme.brightness),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1D4ED8).withValues(
                          alpha: theme.brightness == Brightness.dark
                              ? 0.28
                              : 0.20,
                        ),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            !_isEditing && _isInstallment
                                ? (_inputByInstallmentValue
                                      ? 'Valor da parcela *'
                                      : 'Valor total da compra *')
                                : 'Valor total *',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.90),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Campos com * obrigatórios',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _amountController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {
                          if (_isGroup &&
                              _splitType == SplitType.exact &&
                              _manuallyEditedMemberIds.isEmpty &&
                              _exactSplitTargetCents > 0) {
                            _applyEqualToExactControllers();
                          }
                        }),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                        cursorColor: Colors.white,
                        decoration: InputDecoration(
                          hintText: '0,00',
                          hintStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.45),
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                          prefixText: 'R\$ ',
                          prefixStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.9),
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                          ),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.14),
                          errorStyle: const TextStyle(
                            color: Color(0xFFFECACA),
                            fontWeight: FontWeight.w700,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.25),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: Colors.white,
                              width: 1.5,
                            ),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: Color(0xFFFCA5A5),
                              width: 1.5,
                            ),
                          ),
                          focusedErrorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: Color(0xFFFCA5A5),
                              width: 1.8,
                            ),
                          ),
                          suffixIcon: IconButton(
                            tooltip: 'Abrir calculadora',
                            icon: const Icon(
                              Icons.calculate_outlined,
                              color: Colors.white,
                              size: 22,
                            ),
                            onPressed: _openAmountCalculator,
                          ),
                        ),
                        validator: (value) {
                          final parsed = CurrencyUtils.parseToCents(
                            value ?? '',
                          );
                          if (parsed == null || parsed <= 0) {
                            return 'Informe um valor maior que zero.';
                          }
                          return null;
                        },
                      ),
                      if (!_isEditing) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.22),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _HeroModeButton(
                                  label: 'À vista',
                                  selected: !_isInstallment,
                                  onTap: () => _setInstallmentMode(false),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: _HeroModeButton(
                                  label: _isInstallment
                                      ? 'Parcelado (${_installmentCount}x)'
                                      : 'Parcelado',
                                  selected: _isInstallment,
                                  onTap: () => _setInstallmentMode(true),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (!_isEditing && _isInstallment) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _HeroModeButton(
                                  label: 'Informar total',
                                  selected: !_inputByInstallmentValue,
                                  onTap: () =>
                                      _setInputByInstallmentValue(false),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: _HeroModeButton(
                                  label: 'Informar parcela',
                                  selected: _inputByInstallmentValue,
                                  onTap: () =>
                                      _setInputByInstallmentValue(true),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_parsedTotalCents > 0) ...[
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  _inputByInstallmentValue
                                      ? 'Total calculado (${_installmentCount}x):'
                                      : 'Valor por parcela (${_installmentCount}x):',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.88),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _inputByInstallmentValue
                                    ? CurrencyUtils.formatCents(
                                        _parsedTotalCents,
                                      )
                                    : CurrencyUtils.formatCents(
                                        (_parsedTotalCents / _installmentCount)
                                            .round(),
                                      ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // ── Card 1: Descrição * e Categoria ──
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _FormSectionHeader(
                          title: 'O que você comprou',
                          badge: 'Obrigatório *',
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _titleController,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Descrição *',
                            hintText: 'Ex: Mercado, TV Online, Pizza',
                            prefixIcon: Icon(Icons.description_outlined),
                          ),
                          validator: (value) {
                            if (value == null || value.trim().length < 2) {
                              return 'Informe uma descrição para a despesa.';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(
                                  'cat_${categoryOptions.length}_$_selectedCategoryKey',
                                ),
                                isExpanded: true,
                                initialValue: _selectedCategoryKey,
                                decoration: const InputDecoration(
                                  labelText: 'Categoria',
                                  prefixIcon: Icon(Icons.category_outlined),
                                ),
                                items: categoryOptions
                                    .map(
                                      (option) => DropdownMenuItem<String>(
                                        value: option.key,
                                        child: Row(
                                          children: [
                                            Icon(option.icon, size: 18),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                option.label,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (value) {
                                  if (value == null) return;
                                  final selected = categoryOptions.firstWhere(
                                    (o) => o.key == value,
                                  );
                                  setState(() {
                                    _category = selected.builtInCategory;
                                    _selectedCustomCategory =
                                        selected.customCategory;
                                  });
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: OutlinedButton.icon(
                                onPressed: _quickAddCategory,
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 14,
                                  ),
                                ),
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('Nova'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // ── Card 2: Pagamento * e Data / Vencimento ──
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _FormSectionHeader(
                          title: 'Pagamento & Vencimento',
                          badge: 'Obrigatório *',
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String?>(
                                key: ValueKey(
                                  'pm_${_isGroup ? widget.group!.id : 'p'}_${paymentMethods.length}_$validPaymentMethodId',
                                ),
                                isExpanded: true,
                                initialValue: validPaymentMethodId,
                                decoration: InputDecoration(
                                  labelText: _isGroup
                                      ? 'Forma de pagamento (Grupo) *'
                                      : 'Forma de pagamento *',
                                  prefixIcon: const Icon(
                                    Icons.credit_card_outlined,
                                  ),
                                ),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('Selecione...'),
                                  ),
                                  ...paymentMethods.map(
                                    (method) => DropdownMenuItem<String?>(
                                      value: method.id,
                                      child: Text(
                                        _formatPaymentMethodLabel(method),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                validator: (value) {
                                  if (value == null || value.isEmpty) {
                                    return 'Selecione uma forma de pagamento.';
                                  }
                                  return null;
                                },
                                onChanged: (value) {
                                  PaymentMethod? pickedMethod;
                                  if (value != null) {
                                    for (final m in paymentMethods) {
                                      if (m.id == value) {
                                        pickedMethod = m;
                                        break;
                                      }
                                    }
                                  }
                                  setState(() {
                                    _selectedPaymentMethodId = value;
                                    _applyCardDueDateIfApplicable(pickedMethod);
                                  });
                                },
                              ),
                            ),
                            if (_isGroup) ...[
                              const SizedBox(width: 8),
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: OutlinedButton.icon(
                                  onPressed: _quickAddGroupPaymentMethod,
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 14,
                                    ),
                                  ),
                                  icon: const Icon(Icons.add, size: 18),
                                  label: const Text('Nova'),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (_autoDueDateCardName != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primaryContainer
                                  .withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.event_available_outlined,
                                  size: 16,
                                  color: theme.colorScheme.onPrimaryContainer,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'Vencimento calculado: ${_dateFormat.format(_selectedDate)} ($_autoDueDateCardName)',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color:
                                          theme.colorScheme.onPrimaryContainer,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_isGroup && paymentMethods.isEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Toque em "+ Nova" para cadastrar o cartão ou forma de pagamento do grupo.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Builder(
                          builder: (context) {
                            final isCreditCard =
                                selectedPaymentMethod?.type ==
                                PaymentMethodType.creditCard;
                            final purchaseLabel = isCreditCard
                                ? 'Data da compra *'
                                : 'Data do pagamento *';
                            final showPurchaseErr =
                                _purchaseDateValidationError &&
                                _purchaseDate == null;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: InkWell(
                                        onTap: () => _pickPurchaseDate(
                                          selectedPaymentMethod,
                                        ),
                                        borderRadius: BorderRadius.circular(14),
                                        child: InputDecorator(
                                          decoration: InputDecoration(
                                            labelText: purchaseLabel,
                                            errorText: showPurchaseErr
                                                ? (isCreditCard
                                                      ? 'Informe a data da compra.'
                                                      : 'Informe a data do pagamento.')
                                                : null,
                                            prefixIcon: Icon(
                                              isCreditCard
                                                  ? Icons.shopping_bag_outlined
                                                  : Icons.payments_outlined,
                                              size: 18,
                                            ),
                                            suffixIcon: const Icon(
                                              Icons.edit_calendar_outlined,
                                              size: 18,
                                            ),
                                          ),
                                          child: Text(
                                            _purchaseDate != null
                                                ? _dateFormat.format(
                                                    _purchaseDate!,
                                                  )
                                                : 'Selecionar data',
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  fontWeight:
                                                      _purchaseDate != null
                                                      ? FontWeight.w600
                                                      : FontWeight.normal,
                                                  color: _purchaseDate != null
                                                      ? theme
                                                            .colorScheme
                                                            .onSurface
                                                      : theme
                                                            .colorScheme
                                                            .onSurfaceVariant,
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: OutlinedButton(
                                        onPressed: () => _setPurchaseDate(
                                          DateTime.now(),
                                          selectedPaymentMethod,
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 14,
                                          ),
                                        ),
                                        child: const Text('Hoje'),
                                      ),
                                    ),
                                  ],
                                ),
                                if (isCreditCard || _isInstallment) ...[
                                  const SizedBox(height: 12),
                                  InkWell(
                                    onTap: _pickDate,
                                    borderRadius: BorderRadius.circular(14),
                                    child: InputDecorator(
                                      decoration: InputDecoration(
                                        labelText: !_isEditing && _isInstallment
                                            ? (_paidInstallmentsCount > 0
                                                  ? 'Última parcela paga'
                                                  : 'Data da 1ª parcela')
                                            : 'Data de vencimento',
                                        prefixIcon: const Icon(
                                          Icons.calendar_today_outlined,
                                          size: 18,
                                        ),
                                        suffixIcon: const Icon(
                                          Icons.edit_calendar_outlined,
                                          size: 18,
                                        ),
                                      ),
                                      child: Text(
                                        _dateFormat.format(_selectedDate),
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),

                // ── Card 3: Parcelamento (exibido quando Parcelado está ativo) ──
                if (!_isEditing && _isInstallment) ...[
                  const SizedBox(height: 12),
                  _buildInstallmentsCard(theme),
                ],

                // ── Card 4: Divisão no Grupo ──
                if (_isGroup) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const _FormSectionHeader(
                            title: 'Divisão no Grupo',
                            badge: 'Obrigatório *',
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: _paidByUserId,
                            decoration: const InputDecoration(
                              labelText: 'Quem pagou?',
                              prefixIcon: Icon(Icons.person_outline),
                            ),
                            items: widget.group!.sortedMembers
                                .map(
                                  (member) => DropdownMenuItem(
                                    value: member.id,
                                    child: Text(member.name),
                                  ),
                                )
                                .toList(),
                            onChanged: (value) {
                              if (value != null) {
                                setState(() => _paidByUserId = value);
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          SegmentedButton<SplitType>(
                            segments: const [
                              ButtonSegment(
                                value: SplitType.equal,
                                icon: Icon(Icons.balance_rounded),
                                label: Text('Igual para todos'),
                              ),
                              ButtonSegment(
                                value: SplitType.exact,
                                icon: Icon(Icons.tune_rounded),
                                label: Text('Valores diferentes'),
                              ),
                            ],
                            selected: {_splitType},
                            onSelectionChanged: (selection) {
                              final next = selection.first;
                              setState(() {
                                _splitType = next;
                                if (next == SplitType.exact &&
                                    _areAllExactControllersEmpty &&
                                    _exactSplitTargetCents > 0) {
                                  _applyEqualToExactControllers(
                                    clearLocks: true,
                                  );
                                }
                              });
                            },
                          ),
                          const SizedBox(height: 12),
                          if (_splitType == SplitType.equal)
                            _buildEqualSplitCard(theme)
                          else
                            _buildExactSplitCard(theme, financialColors),
                        ],
                      ),
                    ),
                  ),
                ],

                // ── Card 5: Localização * (Obrigatória) ──
                const SizedBox(height: 12),
                _buildLocationSection(
                  theme: theme,
                  isRequired: isLocationRequired,
                ),

                // ── Card 6: Comprovante e Observações (Opcionais) ──
                const SizedBox(height: 12),
                _buildReceiptCard(theme),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const _FormSectionHeader(
                          title: 'Observações',
                          badge: 'Opcional',
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _notesController,
                          maxLines: 2,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            hintText: 'Anotações adicionais sobre a compra...',
                            prefixIcon: Icon(Icons.notes_outlined),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: (_isProcessingReceipt || _isSaving)
                      ? null
                      : () => _save(paymentMethods),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.check_rounded),
                  label: Text(
                    _isEditing
                        ? 'Salvar alterações'
                        : _isInstallment
                        ? (_paidInstallmentsCount > 0
                              ? 'Salvar ${_installmentCount - _paidInstallmentsCount} parcelas '
                                    '(${_paidInstallmentsCount + 1}/$_installmentCount a $_installmentCount/$_installmentCount)'
                              : 'Salvar compra em ${_installmentCount}x')
                        : (_isGroup
                              ? 'Salvar despesa no grupo'
                              : 'Salvar despesa'),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInstallmentsCard(ThemeData theme) {
    final total = _parsedTotalCents;
    final perInstallmentExact = _tryParsePerInstallmentExactSplits();
    final splits = _tryComputeCurrentSplits(total);
    final financialColors = theme.extension<FinancialColors>();
    final positiveColor = financialColors?.positive ?? Colors.green;
    List<InstallmentPlanItem>? previewPlan;

    if (_isInstallment && total > 0) {
      try {
        if (perInstallmentExact != null) {
          previewPlan =
              InstallmentCalculator.generatePlanFromPerInstallmentSplits(
                perInstallmentSplits: perInstallmentExact,
                installmentCount: _installmentCount,
                paidInstallmentsCount: _paidInstallmentsCount,
                firstDate: _selectedDate,
              );
        } else if (splits != null) {
          previewPlan = InstallmentCalculator.generatePlan(
            totalAmountInCents: total,
            installmentCount: _installmentCount,
            paidInstallmentsCount: _paidInstallmentsCount,
            firstDate: _selectedDate,
            totalSplits: splits,
          );
        }
      } catch (_) {
        previewPlan = null;
      }
    }

    const quickOptions = [2, 3, 4, 6, 10, 12];
    final remainingCount = (_installmentCount - _paidInstallmentsCount).clamp(
      1,
      _installmentCount,
    );
    final remainingTotalCents = previewPlan?.fold<int>(
      0,
      (sum, item) => sum + item.amountInCents,
    );
    final alreadyPaidCents = remainingTotalCents != null
        ? (total - remainingTotalCents).clamp(0, total)
        : 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(
                Icons.calendar_month_rounded,
                color: theme.colorScheme.primary,
              ),
              title: const Text(
                'Compra parcelada',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                _isGroup
                    ? 'Gera parcelas mensais divididas entre o grupo'
                    : 'Divide o valor em parcelas mensais',
              ),
              value: _isInstallment,
              onChanged: _setInstallmentMode,
            ),
            if (_isInstallment) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: quickOptions.map((n) {
                  return ChoiceChip(
                    label: Text('${n}x'),
                    selected: _installmentCount == n,
                    onSelected: (_) => _setInstallmentCount(n),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _installmentsController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
                decoration: const InputDecoration(
                  labelText: 'Número de parcelas (2 a 48)',
                  prefixIcon: Icon(Icons.format_list_numbered_rounded),
                ),
                onChanged: (value) {
                  final parsed = int.tryParse(value);
                  if (parsed != null &&
                      parsed >= InstallmentCalculator.minInstallments &&
                      parsed <= InstallmentCalculator.maxInstallments) {
                    setState(() {
                      _installmentCount = parsed;
                      if (_paidInstallmentsCount >= parsed) {
                        _paidInstallmentsCount = parsed - 1;
                      }
                      if (_splitType == SplitType.exact &&
                          _manuallyEditedMemberIds.isEmpty &&
                          _exactSplitTargetCents > 0) {
                        _applyEqualToExactControllers();
                      }
                    });
                  }
                },
                validator: (value) {
                  if (!_isInstallment) return null;
                  final parsed = int.tryParse(value?.trim() ?? '');
                  if (parsed == null ||
                      parsed < InstallmentCalculator.minInstallments ||
                      parsed > InstallmentCalculator.maxInstallments) {
                    return 'Informe um número entre 2 e 48.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Parcelas já pagas (retroativo)',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _paidInstallmentsCount == 0
                                    ? 'Lançar todas as $_installmentCount parcelas'
                                    : 'Última paga em ${_dateFormat.format(_selectedDate)} · '
                                          'próxima (${_paidInstallmentsCount + 1}/$_installmentCount) no mês seguinte',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.outlined(
                          tooltip: 'Diminuir parcelas pagas',
                          visualDensity: VisualDensity.compact,
                          onPressed: _paidInstallmentsCount > 0
                              ? () => _setPaidInstallmentsCount(
                                  _paidInstallmentsCount - 1,
                                )
                              : null,
                          icon: const Icon(Icons.remove, size: 18),
                        ),
                        SizedBox(
                          width: 34,
                          child: Text(
                            '$_paidInstallmentsCount',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        IconButton.outlined(
                          tooltip: 'Aumentar parcelas pagas',
                          visualDensity: VisualDensity.compact,
                          onPressed:
                              _paidInstallmentsCount < _installmentCount - 1
                              ? () => _setPaidInstallmentsCount(
                                  _paidInstallmentsCount + 1,
                                )
                              : null,
                          icon: const Icon(Icons.add, size: 18),
                        ),
                      ],
                    ),
                    if (_paidInstallmentsCount > 0) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: SizedBox(
                          height: 6,
                          child: Row(
                            children: [
                              Expanded(
                                flex: _paidInstallmentsCount,
                                child: ColoredBox(color: positiveColor),
                              ),
                              Expanded(
                                flex: remainingCount,
                                child: ColoredBox(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (previewPlan != null && previewPlan.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(
                      alpha: 0.6,
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _paidInstallmentsCount > 0
                            ? 'Resumo do parcelamento ($remainingCount de $_installmentCount restantes)'
                            : 'Prévia do parcelamento (${previewPlan.length}x)',
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (_paidInstallmentsCount > 0) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Compra original (${_installmentCount}x):',
                              style: theme.textTheme.bodySmall,
                            ),
                            Text(
                              CurrencyUtils.formatCents(total),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Já pago ($_paidInstallmentsCount ${_paidInstallmentsCount == 1 ? 'parcela' : 'parcelas'}):',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: positiveColor,
                              ),
                            ),
                            Text(
                              '- ${CurrencyUtils.formatCents(alreadyPaidCents)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: positiveColor,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Restante a lançar:',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              CurrencyUtils.formatCents(
                                remainingTotalCents ?? 0,
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.primary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 14),
                        Text(
                          _paidInstallmentsCount == 1
                              ? 'Paga (1/$_installmentCount): ${_dateFormat.format(_selectedDate)}'
                              : 'Pagas (1/$_installmentCount a $_paidInstallmentsCount/$_installmentCount): '
                                    '${_dateFormat.format(InstallmentCalculator.firstPaidDate(lastPaidDate: _selectedDate, paidInstallmentsCount: _paidInstallmentsCount))} '
                                    'a ${_dateFormat.format(_selectedDate)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: positiveColor,
                          ),
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        'Próxima (${previewPlan.first.installmentNumber}/${previewPlan.first.installmentTotal}): '
                        '${CurrencyUtils.formatCents(previewPlan.first.amountInCents)} em ${_dateFormat.format(previewPlan.first.dueDate)}'
                        '\nÚltima (${previewPlan.last.installmentNumber}/${previewPlan.last.installmentTotal}): '
                        '${CurrencyUtils.formatCents(previewPlan.last.amountInCents)} em ${_dateFormat.format(previewPlan.last.dueDate)}',
                        style: theme.textTheme.bodySmall,
                      ),
                      if (_isGroup && splits != null) ...[
                        const Divider(height: 16),
                        ...splits.entries.map((entry) {
                          final memberName = widget.group!.memberName(
                            entry.key,
                          );
                          final firstShare =
                              previewPlan!.first.splits[entry.key] ?? 0;
                          final memberRemaining = previewPlan.fold<int>(
                            0,
                            (s, item) => s + (item.splits[entry.key] ?? 0),
                          );
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    memberName,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${previewPlan.length}x ~${CurrencyUtils.formatCents(firstShare)} '
                                  '(${CurrencyUtils.formatCents(memberRemaining)})',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildReceiptCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.receipt_long_rounded,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Nota Fiscal / Comprovante',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isProcessingReceipt)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 12),
                    Text('Comprimindo nota fiscal...'),
                  ],
                ),
              )
            else if (_newPickedReceipt != null)
              _buildNewReceiptPreview(theme, _newPickedReceipt!)
            else if (_hasExistingReceipt)
              _buildExistingReceiptPreview(theme, widget.existing!)
            else
              Text(
                _isInstallment && !_isEditing
                    ? 'A nota fiscal anexada será vinculada à 1ª parcela da compra (funciona offline).'
                    : 'Anexe uma foto ou PDF. As fotos são comprimidas automaticamente mantendo os valores legíveis (funciona offline).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _isProcessingReceipt
                      ? null
                      : () => _pickReceipt((p) => p.pickFromCamera()),
                  icon: const Icon(Icons.camera_alt_outlined, size: 18),
                  label: const Text('Câmera'),
                ),
                OutlinedButton.icon(
                  onPressed: _isProcessingReceipt
                      ? null
                      : () => _pickReceipt((p) => p.pickFromGallery()),
                  icon: const Icon(Icons.photo_library_outlined, size: 18),
                  label: const Text('Galeria'),
                ),
                OutlinedButton.icon(
                  onPressed: _isProcessingReceipt
                      ? null
                      : () => _pickReceipt((p) => p.pickFromFiles()),
                  icon: const Icon(Icons.attach_file_rounded, size: 18),
                  label: const Text('Arquivo / PDF'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNewReceiptPreview(ThemeData theme, PickedReceipt picked) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          if (picked.isPdf)
            Icon(
              Icons.picture_as_pdf_rounded,
              size: 44,
              color: theme.colorScheme.error,
            )
          else
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: kIsWeb && picked.bytes != null
                  ? Image.memory(
                      picked.bytes!,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                    )
                  : Image.file(
                      File(picked.localPath),
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                    ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  picked.fileName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  '${picked.isPdf ? 'PDF' : 'Imagem comprimida'} • ${picked.formattedSize}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Remover anexo',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => setState(() => _newPickedReceipt = null),
          ),
        ],
      ),
    );
  }

  Widget _buildExistingReceiptPreview(ThemeData theme, Expense existing) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            existing.isReceiptPdf
                ? Icons.picture_as_pdf_rounded
                : Icons.image_outlined,
            size: 36,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  existing.receiptFileName ?? 'Nota fiscal anexada',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  existing.isReceiptSynced
                      ? 'Sincronizada na nuvem'
                      : existing.isReceiptPending
                      ? 'Aguardando sincronização'
                      : 'Erro no envio (toque em visualizar)',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Visualizar nota',
            icon: const Icon(Icons.visibility_outlined),
            onPressed: () => context.push('/receipt-viewer', extra: existing),
          ),
          IconButton(
            tooltip: 'Remover anexo',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => setState(() => _removeExistingReceipt = true),
          ),
        ],
      ),
    );
  }

  Widget _buildEqualSplitCard(ThemeData theme) {
    final members = widget.group!.sortedMembers;
    final total = _parsedTotalCents;

    Map<String, int> preview = const {};
    if (total > 0 && _selectedParticipantIds.isNotEmpty) {
      preview = SplitCalculator.calculateEqualSplit(
        totalAmountInCents: total,
        participantIds: _selectedParticipantIds.toList(),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          children: members.map((member) {
            final isSelected = _selectedParticipantIds.contains(member.id);
            final share = preview[member.id];

            return CheckboxListTile(
              value: isSelected,
              title: Text(member.name),
              secondary: share != null
                  ? Text(
                      CurrencyUtils.formatCents(share),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    )
                  : null,
              onChanged: (checked) {
                setState(() {
                  if (checked == true) {
                    _selectedParticipantIds.add(member.id);
                  } else {
                    _selectedParticipantIds.remove(member.id);
                  }
                });
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildExactSplitCard(
    ThemeData theme,
    FinancialColors? financialColors,
  ) {
    final members = widget.group!.sortedMembers;
    final isPerInstallment = _isExactSplitPerInstallment;
    final target = _exactSplitTargetCents;
    final showInstallmentToggle = _isInstallment && !_isEditing;

    var currentSum = 0;
    for (final controller in _exactControllers.values) {
      final parsed = CurrencyUtils.parseToCents(controller.text);
      if (parsed != null && parsed > 0) {
        currentSum += parsed;
      }
    }
    final remaining = target - currentSum;

    final Color statusColor;
    final String statusText;
    if (target <= 0) {
      statusColor = theme.colorScheme.onSurfaceVariant;
      statusText = isPerInstallment
          ? 'Informe o valor da parcela acima para conferir a divisão.'
          : 'Informe o valor total acima para conferir a divisão.';
    } else if (remaining == 0) {
      statusColor = financialColors?.positive ?? Colors.green;
      if (isPerInstallment) {
        final calculatedTotal =
            InstallmentCalculator.totalFromInstallmentAmount(
              installmentAmountInCents: target,
              installmentCount: _installmentCount,
            );
        statusText =
            'Parcela conferida: ${CurrencyUtils.formatCents(target)} ✓ · Total (${_installmentCount}x): ${CurrencyUtils.formatCents(calculatedTotal)}';
      } else {
        statusText = 'Total conferido: ${CurrencyUtils.formatCents(target)} ✓';
      }
    } else if (remaining > 0) {
      statusColor = theme.colorScheme.primary;
      statusText = isPerInstallment
          ? 'Faltam ${CurrencyUtils.formatCents(remaining)} para completar a parcela.'
          : 'Faltam ${CurrencyUtils.formatCents(remaining)} para completar o total.';
    } else {
      statusColor = financialColors?.negative ?? theme.colorScheme.error;
      statusText = isPerInstallment
          ? 'Ultrapassou a parcela em ${CurrencyUtils.formatCents(remaining.abs())}.'
          : 'Ultrapassou o total em ${CurrencyUtils.formatCents(remaining.abs())}.';
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    showInstallmentToggle
                        ? (isPerInstallment
                              ? 'Valor da parcela por pessoa'
                              : 'Valor total por pessoa')
                        : 'Valor por pessoa',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: target > 0 ? _fillExactEqually : null,
                  child: const Text('Preencher igual'),
                ),
              ],
            ),
            if (showInstallmentToggle) ...[
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment<bool>(
                    value: true,
                    label: Text('Por parcela'),
                  ),
                  ButtonSegment<bool>(
                    value: false,
                    label: Text('Valor total'),
                  ),
                ],
                selected: {_exactSplitByInstallment},
                onSelectionChanged: (selection) =>
                    _setExactSplitByInstallment(selection.first),
              ),
              const SizedBox(height: 12),
            ] else
              const SizedBox(height: 8),
            ...members.map((member) {
              final controller = _exactControllers[member.id]!;
              final memberCents = CurrencyUtils.parseToCents(controller.text) ?? 0;
              String? secondaryHint;
              if (showInstallmentToggle && memberCents > 0) {
                if (isPerInstallment) {
                  final memberTotal =
                      InstallmentCalculator.totalFromInstallmentAmount(
                        installmentAmountInCents: memberCents,
                        installmentCount: _installmentCount,
                      );
                  secondaryHint =
                      'Total (${_installmentCount}x): ${CurrencyUtils.formatCents(memberTotal)}';
                } else {
                  final memberInstallment =
                      (memberCents / _installmentCount).round();
                  secondaryHint =
                      'Parcela (${_installmentCount}x): ${CurrencyUtils.formatCents(memberInstallment)}';
                }
              }

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            member.name,
                            style: theme.textTheme.bodyLarge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (secondaryHint != null)
                            Text(
                              secondaryHint,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: controller,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (value) =>
                            _onExactMemberChanged(member.id, value),
                        decoration: const InputDecoration(
                          prefixText: 'R\$ ',
                          hintText: '0,00',
                          isDense: true,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            const Divider(),
            const SizedBox(height: 6),
            Text(
              statusText,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationSection({
    required ThemeData theme,
    required bool isRequired,
  }) {
    final homeLocation = ref.watch(
      appSettingsProvider.select((s) => s.homeLocation),
    );
    final showError = _locationValidationError && isRequired && _location == null;
    final borderColor = showError
        ? theme.colorScheme.error
        : theme.colorScheme.outlineVariant;

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: borderColor, width: showError ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.location_on_outlined,
                  size: 20,
                  color: showError
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Localização',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: isRequired
                        ? (showError
                              ? theme.colorScheme.errorContainer
                              : theme.colorScheme.secondaryContainer)
                        : theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    isRequired ? 'Obrigatório *' : 'Opcional',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: isRequired
                          ? (showError
                                ? theme.colorScheme.onErrorContainer
                                : theme.colorScheme.onSecondaryContainer)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            if (_isGroup) ...[
              const SizedBox(height: 4),
              Text(
                'Compartilhado com todos os membros do grupo.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 10),
            if (_location != null) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.6,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      _location!.isAddressPending
                          ? Icons.gps_fixed_rounded
                          : Icons.place_rounded,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _location!.displayTitle,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (_location!.hasName)
                            Text(
                              _location!.address,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          if (_location!.isAddressPending)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Offline: endereço será resolvido ao reconectar.',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Alterar local',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: _openLocationPicker,
                    ),
                    IconButton(
                      tooltip: 'Remover local',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => _location = null),
                    ),
                  ],
                ),
              ),
              if (homeLocation != null &&
                  _location!.address != homeLocation.address) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: _useHomeLocationForOnlinePurchase,
                    icon: const Icon(Icons.home_outlined, size: 16),
                    label: const Text('Usar endereço de casa (compra online)'),
                  ),
                ),
              ],
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _isCapturingLocation
                          ? null
                          : _captureCurrentLocation,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                      ),
                      icon: _isCapturingLocation
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.my_location_rounded, size: 18),
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _isCapturingLocation
                              ? 'Buscando GPS...'
                              : 'Posição atual',
                          maxLines: 1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _openLocationPicker,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 12,
                        ),
                      ),
                      icon: const Icon(Icons.search_rounded, size: 18),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Pesquisar local', maxLines: 1),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _useHomeLocationForOnlinePurchase,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                  ),
                  icon: const Icon(Icons.home_outlined, size: 18),
                  label: Text(
                    homeLocation != null
                        ? 'Compra online • ${homeLocation.displayTitle}'
                        : 'Compra online • Definir endereço de casa',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (showError) ...[
                const SizedBox(height: 8),
                Text(
                  'Informe a localização (GPS, Casa ou Mapa) para salvar esta despesa.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _HeroModeButton extends StatelessWidget {
  const _HeroModeButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 8),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: selected
                  ? const Color(0xFF1E3A8A)
                  : Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ),
      ),
    );
  }
}

class _FormSectionHeader extends StatelessWidget {
  const _FormSectionHeader({required this.title, required this.badge});

  final String title;
  final String badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isRequired = badge.contains('*');
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          badge,
          style: theme.textTheme.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: isRequired
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
