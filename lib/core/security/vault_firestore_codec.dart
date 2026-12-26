import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'personal_vault_service.dart';

/// Resultado da migração de dados pessoais legados para o formato cifrado.
class VaultMigrationReport {
  const VaultMigrationReport({
    required this.expensesMigrated,
    required this.fixedExpensesMigrated,
    required this.extraIncomesMigrated,
    required this.paymentMethodsMigrated,
    required this.salaryMigrated,
  });

  final int expensesMigrated;
  final int fixedExpensesMigrated;
  final int extraIncomesMigrated;
  final int paymentMethodsMigrated;
  final bool salaryMigrated;

  int get totalDocsMigrated =>
      expensesMigrated +
      fixedExpensesMigrated +
      extraIncomesMigrated +
      paymentMethodsMigrated +
      (salaryMigrated ? 1 : 0);
}

/// Codec transparente de documentos pessoais do Firestore usando AES-256-GCM.
///
/// - Gravação (`pack`): separa metadados técnicos mínimos (`keepPlainKeys`)
///   e cifra todo o restante no envelope `enc: {n, c, m}` com `encVersion: 1`.
/// - Leitura (`unpack`): se `encVersion == 1`, descriptografa e mescla com
///   os metadados técnicos; se for legado (sem `encVersion`), retorna intacto.
class VaultFirestoreCodec {
  VaultFirestoreCodec._();

  static const int currentEncVersion = 1;

  /// Chaves que permanecem em claro nas despesas pessoais para ordenação,
  /// regras de segurança e atualizações parciais rápidas (`toggleExpensePaid`,
  /// `updateReceiptStatus`). Todos os dados financeiros/sensíveis vão cifrados.
  static const Set<String> expensePlainKeys = {
    'ownerId',
    'date',
    'isPaid',
    'paidAt',
    'receiptStatus',
    'createdAt',
    'updatedAt',
  };

  /// Chaves mantidas em claro nas despesas de grupo para ordenação,
  /// consenso de exclusão (`deletionRequest`), status de recibo e regras.
  static const Set<String> groupExpensePlainKeys = {
    'groupId',
    'ownerId',
    'paidByUserId',
    'date',
    'isPaid',
    'paidAt',
    'receiptStatus',
    'deletionRequest',
    'createdAt',
    'updatedAt',
  };

  static const Set<String> fixedExpensePlainKeys = {
    'isActive',
    'createdAt',
    'updatedAt',
  };

  static const Set<String> extraIncomePlainKeys = {
    'monthKey',
    'createdAt',
    'updatedAt',
  };

  static const Set<String> paymentMethodPlainKeys = {
    'createdAt',
    'updatedAt',
  };

  /// Prepara um documento para escrita no Firestore.
  /// Se o cofre do usuário [uid] estiver desbloqueado, cifra todos os campos
  /// exceto [keepPlainKeys].
  static Future<Map<String, dynamic>> pack({
    required String uid,
    required Map<String, dynamic> fullData,
    Set<String> keepPlainKeys = const {},
    Uint8List? explicitDek,
  }) async {
    final dek = explicitDek ?? PersonalVaultSession.instance.dekFor(uid);
    if (dek == null) return fullData;

    final plainMeta = <String, dynamic>{};
    final secretPayload = <String, dynamic>{};

    for (final entry in fullData.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key == 'enc' || key == 'encVersion') continue;

      if (keepPlainKeys.contains(key)) {
        plainMeta[key] = value;
      } else if (value is! FieldValue) {
        // FieldValue (ex.: serverTimestamp) nunca entra no JSON cifrado
        secretPayload[key] = value;
      }
    }

    final enc = await PersonalVaultCrypto.encryptJsonMap(secretPayload, dek);
    return <String, dynamic>{
      ...plainMeta,
      'encVersion': currentEncVersion,
      'enc': enc,
    };
  }

  /// Lê um documento do Firestore (cifrado ou legado).
  /// Campos presentes fora de `enc` (como `isPaid`, `paidAt`, `receiptStatus`)
  /// têm precedência sobre cópias antigas dentro do envelope.
  static Future<Map<String, dynamic>> unpack({
    required String uid,
    required Map<String, dynamic> rawData,
    Uint8List? explicitDek,
  }) async {
    final encVersion = (rawData['encVersion'] as num?)?.toInt();
    final enc = rawData['enc'];
    if (encVersion == null || enc is! Map) {
      return rawData;
    }

    final dek = explicitDek ?? PersonalVaultSession.instance.dekFor(uid);
    if (dek == null) {
      return rawData;
    }

    final decrypted = await PersonalVaultCrypto.decryptJsonMap(
      enc.cast<String, dynamic>(),
      dek,
    );

    final merged = <String, dynamic>{...decrypted};
    for (final entry in rawData.entries) {
      if (entry.key == 'enc' || entry.key == 'encVersion') continue;
      merged[entry.key] = entry.value;
    }
    return merged;
  }

  /// Cifra o salário mensal (`monthlySalaryInCents`) em um envelope seguro.
  static Future<Map<String, dynamic>> packSalary({
    required String uid,
    required int? salaryInCents,
    Uint8List? explicitDek,
  }) async {
    final dek = explicitDek ?? PersonalVaultSession.instance.dekFor(uid);
    if (dek == null) {
      return {
        'monthlySalaryInCents': salaryInCents,
        'updatedAt': FieldValue.serverTimestamp(),
      };
    }

    if (salaryInCents == null || salaryInCents <= 0) {
      return {
        'monthlySalaryInCents': FieldValue.delete(),
        'encryptedSalary': FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      };
    }

    final enc = await PersonalVaultCrypto.encryptJsonMap({
      'monthlySalaryInCents': salaryInCents,
    }, dek);

    return {
      'monthlySalaryInCents': FieldValue.delete(),
      'encryptedSalary': {
        'encVersion': currentEncVersion,
        'enc': enc,
      },
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Lê o salário mensal a partir do documento `users/<uid>` (cifrado ou legado).
  static Future<int?> unpackSalary({
    required String uid,
    required Map<String, dynamic>? userData,
    Uint8List? explicitDek,
  }) async {
    if (userData == null) return null;

    final encrypted = userData['encryptedSalary'];
    if (encrypted is Map && encrypted['enc'] is Map) {
      final dek = explicitDek ?? PersonalVaultSession.instance.dekFor(uid);
      if (dek != null) {
        final plain = await PersonalVaultCrypto.decryptJsonMap(
          (encrypted['enc'] as Map).cast<String, dynamic>(),
          dek,
        );
        final raw = plain['monthlySalaryInCents'];
        if (raw is num) {
          final cents = raw.toInt();
          return cents > 0 ? cents : null;
        }
      }
    }

    final legacy = userData['monthlySalaryInCents'];
    if (legacy is num) {
      final cents = legacy.toInt();
      return cents > 0 ? cents : null;
    }
    return null;
  }
}

/// Migra de forma idempotente todos os documentos pessoais legados (em texto claro)
/// do usuário para o formato cifrado AES-256-GCM em lotes (`WriteBatch`).
class VaultMigrationService {
  VaultMigrationService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  static const int _batchLimit = 400;

  Future<VaultMigrationReport> migrateUserPersonalData({
    required String uid,
    required Uint8List dek,
    void Function(int done, int total, String stage)? onProgress,
  }) async {
    final userDoc = _firestore.collection('users').doc(uid);

    onProgress?.call(0, 1, 'Analisando dados salvos...');

    final userSnap = await userDoc.get();
    final expensesSnap = await userDoc.collection('expenses').get();
    final fixedSnap = await userDoc.collection('fixed_expenses').get();
    final extrasSnap = await userDoc.collection('extra_incomes').get();
    final methodsSnap = await userDoc.collection('payment_methods').get();

    final legacyExpenses = expensesSnap.docs
        .where((d) => (d.data()['encVersion'] as num?)?.toInt() != 1)
        .toList();
    final legacyFixed = fixedSnap.docs
        .where((d) => (d.data()['encVersion'] as num?)?.toInt() != 1)
        .toList();
    final legacyExtras = extrasSnap.docs
        .where((d) => (d.data()['encVersion'] as num?)?.toInt() != 1)
        .toList();
    final legacyMethods = methodsSnap.docs
        .where((d) => (d.data()['encVersion'] as num?)?.toInt() != 1)
        .toList();

    final userData = userSnap.data();
    final legacySalaryRaw = userData?['monthlySalaryInCents'];
    final hasLegacySalary = legacySalaryRaw is num && legacySalaryRaw > 0;

    final total =
        legacyExpenses.length +
        legacyFixed.length +
        legacyExtras.length +
        legacyMethods.length +
        (hasLegacySalary ? 1 : 0);

    var done = 0;

    Future<void> migrateDocs(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      Set<String> keepPlainKeys,
      String stageLabel,
    ) async {
      if (docs.isEmpty) return;
      for (var i = 0; i < docs.length; i += _batchLimit) {
        final chunk = docs.sublist(
          i,
          i + _batchLimit > docs.length ? docs.length : i + _batchLimit,
        );
        final batch = _firestore.batch();
        for (final doc in chunk) {
          final packed = await VaultFirestoreCodec.pack(
            uid: uid,
            fullData: doc.data(),
            keepPlainKeys: keepPlainKeys,
            explicitDek: dek,
          );
          // Substituição completa (sem merge) remove os campos antigos em texto claro
          batch.set(doc.reference, packed);
          done++;
        }
        onProgress?.call(done, total == 0 ? 1 : total, stageLabel);
        await batch.commit();
      }
    }

    await migrateDocs(
      legacyExpenses,
      VaultFirestoreCodec.expensePlainKeys,
      'Criptografando despesas pessoais...',
    );
    await migrateDocs(
      legacyFixed,
      VaultFirestoreCodec.fixedExpensePlainKeys,
      'Criptografando gastos fixos...',
    );
    await migrateDocs(
      legacyExtras,
      VaultFirestoreCodec.extraIncomePlainKeys,
      'Criptografando entradas extras...',
    );
    await migrateDocs(
      legacyMethods,
      VaultFirestoreCodec.paymentMethodPlainKeys,
      'Criptografando formas de pagamento...',
    );

    if (hasLegacySalary) {
      final salaryUpdate = await VaultFirestoreCodec.packSalary(
        uid: uid,
        salaryInCents: legacySalaryRaw.toInt(),
        explicitDek: dek,
      );
      await userDoc.set(salaryUpdate, SetOptions(merge: true));
      done++;
      onProgress?.call(done, total == 0 ? 1 : total, 'Criptografando salário...');
    }

    await userDoc.set({
      'vault': {'migratedAt': FieldValue.serverTimestamp()},
    }, SetOptions(merge: true));

    return VaultMigrationReport(
      expensesMigrated: legacyExpenses.length,
      fixedExpensesMigrated: legacyFixed.length,
      extraIncomesMigrated: legacyExtras.length,
      paymentMethodsMigrated: legacyMethods.length,
      salaryMigrated: hasLegacySalary,
    );
  }
}
