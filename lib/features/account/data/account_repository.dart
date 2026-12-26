import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/storage/oci_gateway_service.dart';
import '../../../core/security/vault_firestore_codec.dart';
import '../../../core/utils/csv_export.dart';
import '../../expenses/domain/expense.dart';
import '../../finance/domain/extra_income.dart';
import '../../finance/domain/fixed_expense.dart';

class AccountException implements Exception {
  const AccountException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Operações de conta e dados do usuário: reautenticação, troca de senha e
/// e-mail, exportação em CSV e exclusão completa da conta.
class AccountRepository {
  AccountRepository({
    required this._gateway,
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    Connectivity? connectivity,
  }) : _auth = auth ?? FirebaseAuth.instance,
       _firestore = firestore ?? FirebaseFirestore.instance,
       _connectivity = connectivity ?? Connectivity();

  final OciGatewayService _gateway;
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final Connectivity _connectivity;

  static const List<String> _userSubcollections = [
    'expenses',
    'fixed_expenses',
    'extra_incomes',
    'payment_methods',
  ];
  static const int _batchLimit = 400;

  User get _user {
    final user = _auth.currentUser;
    if (user == null) {
      throw const AccountException('Sessão expirada. Entre novamente.');
    }
    return user;
  }

  String? get email => _auth.currentUser?.email;

  bool get hasPasswordProvider =>
      _auth.currentUser?.providerData.any((p) => p.providerId == 'password') ??
      false;

  bool get hasGoogleProvider =>
      _auth.currentUser?.providerData.any(
        (p) => p.providerId == 'google.com',
      ) ??
      false;

  // ---------------------------------------------------------------
  // Reautenticação, senha e e-mail
  // ---------------------------------------------------------------
  Future<void> reauthenticateWithPassword(String password) async {
    final user = _user;
    final userEmail = user.email;
    if (userEmail == null) {
      throw const AccountException('Esta conta não tem e-mail com senha.');
    }
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: userEmail, password: password),
      );
    } on FirebaseAuthException catch (e) {
      throw AccountException(_mapAuthError(e));
    }
  }

  Future<void> reauthenticateWithGoogle() async {
    final user = _user;
    try {
      if (kIsWeb) {
        await user.reauthenticateWithPopup(GoogleAuthProvider());
        return;
      }
      final googleUser = await GoogleSignIn.instance.authenticate();
      final idToken = googleUser.authentication.idToken;
      if (idToken == null) {
        throw const AccountException(
          'Não foi possível validar o token da conta Google.',
        );
      }
      await user.reauthenticateWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const AccountException('Confirmação cancelada.');
      }
      throw AccountException('Erro ao confirmar com Google (${e.code.name}).');
    } on FirebaseAuthException catch (e) {
      throw AccountException(_mapAuthError(e));
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    await reauthenticateWithPassword(currentPassword);
    try {
      await _user.updatePassword(newPassword);
    } on FirebaseAuthException catch (e) {
      throw AccountException(_mapAuthError(e));
    }
  }

  /// Envia um link de confirmação para [newEmail]. O endereço só muda
  /// depois que o usuário confirmar pelo link.
  Future<void> requestEmailChange({
    required String currentPassword,
    required String newEmail,
  }) async {
    await reauthenticateWithPassword(currentPassword);
    try {
      await _user.verifyBeforeUpdateEmail(newEmail.trim());
    } on FirebaseAuthException catch (e) {
      throw AccountException(_mapAuthError(e));
    }
  }

  // ---------------------------------------------------------------
  // Exportação (CSV)
  // ---------------------------------------------------------------
  /// Gera o conteúdo dos arquivos CSV (despesas, gastos fixos e entradas
  /// extras) em memória (mapa `nome_do_arquivo.csv -> conteúdo`).
  /// Compatível com Web, Android, iOS e Desktop.
  Future<Map<String, String>> exportCsvContents() async {
    final uid = _user.uid;
    final userDoc = _firestore.collection('users').doc(uid);

    final expenseDocs = await userDoc.collection('expenses').get();
    final fixedDocs = await userDoc.collection('fixed_expenses').get();
    final extraDocs = await userDoc.collection('extra_incomes').get();

    final expenses = <Expense>[];
    for (final d in expenseDocs.docs) {
      final unpacked = await VaultFirestoreCodec.unpack(
        uid: uid,
        rawData: d.data(),
      );
      expenses.add(Expense.fromMap(d.id, unpacked));
    }
    expenses.sort((a, b) => a.date.compareTo(b.date));

    final fixed = <FixedExpense>[];
    for (final d in fixedDocs.docs) {
      final unpacked = await VaultFirestoreCodec.unpack(
        uid: uid,
        rawData: d.data(),
      );
      fixed.add(FixedExpense.fromMap(d.id, unpacked));
    }

    final extras = <ExtraIncome>[];
    for (final d in extraDocs.docs) {
      final unpacked = await VaultFirestoreCodec.unpack(
        uid: uid,
        rawData: d.data(),
      );
      extras.add(ExtraIncome.fromMap(d.id, unpacked));
    }
    extras.sort((a, b) => a.monthKey.compareTo(b.monthKey));

    final expensesCsv = CsvExport.build(
      headers: const [
        'Data',
        'Descrição',
        'Categoria',
        'Valor (R\$)',
        'Forma de pagamento',
        'Parcela',
        'Local',
        'Observações',
      ],
      rows: [
        for (final e in expenses)
          [
            CsvExport.date(e.date),
            e.title,
            e.categoryLabel,
            CsvExport.money(e.totalAmountInCents),
            e.paymentMethodName ?? '',
            (e.installmentNumber != null && e.installmentTotal != null)
                ? '${e.installmentNumber}/${e.installmentTotal}'
                : '',
            e.location?.displayLabel ?? '',
            e.notes ?? '',
          ],
      ],
    );

    final fixedCsv = CsvExport.build(
      headers: const [
        'Descrição',
        'Categoria',
        'Valor mensal (R\$)',
        'Dia de vencimento',
        'Ativo',
        'Observações',
      ],
      rows: [
        for (final f in fixed)
          [
            f.title,
            f.categoryLabel,
            CsvExport.money(f.amountInCents),
            '${f.dueDay}',
            f.isActive ? 'Sim' : 'Não',
            f.notes ?? '',
          ],
      ],
    );

    final extrasCsv = CsvExport.build(
      headers: const ['Mês', 'Ano', 'Descrição', 'Valor (R\$)', 'Observações'],
      rows: [
        for (final i in extras)
          [
            '${i.month}',
            '${i.year}',
            i.title,
            CsvExport.money(i.amountInCents),
            i.notes ?? '',
          ],
      ],
    );

    final files = <String, String>{
      'despesas.csv': expensesCsv,
      'gastos_fixos.csv': fixedCsv,
      'entradas_extras.csv': extrasCsv,
    };

    return files;
  }

  /// Gera os arquivos CSV de exportação no disco local (Android/iOS/Desktop).
  Future<List<String>> exportData() async {
    final files = await exportCsvContents();
    final tempDir = await getTemporaryDirectory();
    final dir = Directory('${tempDir.path}/exportacao');
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);

    final paths = <String>[];
    for (final entry in files.entries) {
      final file = File('${dir.path}/${entry.key}');
      await file.writeAsString(entry.value);
      paths.add(file.path);
    }
    return paths;
  }

  // ---------------------------------------------------------------
  // Exclusão da conta
  // ---------------------------------------------------------------
  /// Apaga recibos, dados do Firestore e a conta de autenticação.
  ///
  /// Exige internet e uma reautenticação recente (feita antes, pela UI).
  /// A ordem foi pensada para ser refeita com segurança: se algo falhar no
  /// meio, basta tentar de novo.
  Future<void> deleteAccountAndData() async {
    final user = _user;
    final uid = user.uid;

    final connectivity = await _connectivity.checkConnectivity();
    if (connectivity.every((r) => r == ConnectivityResult.none)) {
      throw const AccountException(
        'Conecte-se à internet para excluir a conta.',
      );
    }

    // 1) Grupos do usuário: valida antes de apagar qualquer coisa.
    final groupsSnap = await _firestore
        .collection('groups')
        .where('memberIds', arrayContains: uid)
        .get();

    final soloGroups = <DocumentReference<Map<String, dynamic>>>[];
    for (final group in groupsSnap.docs) {
      final data = group.data();
      final memberIds = List<String>.from(data['memberIds'] as List? ?? []);
      final createdBy = data['createdBy'] as String?;
      final name = (data['name'] as String?) ?? 'sem nome';

      if (createdBy == uid && memberIds.length > 1) {
        throw AccountException(
          'Você criou o grupo "$name" e ele tem outros membros. '
          'Exclua o grupo antes de apagar a conta.',
        );
      }
      if (createdBy == uid && memberIds.length == 1) {
        soloGroups.add(group.reference);
      }
    }

    // 2) Recibos na nuvem (despesas pessoais e de grupos que serão apagados).
    final receiptKeys = <String>{};
    final userDoc = _firestore.collection('users').doc(uid);

    Future<void> collectKeys(
      CollectionReference<Map<String, dynamic>> ref,
    ) async {
      final snap = await ref.get();
      for (final doc in snap.docs) {
        final key = doc.data()['receiptStorageKey'] as String?;
        if (key != null && key.isNotEmpty) receiptKeys.add(key);
      }
    }

    await collectKeys(userDoc.collection('expenses'));
    for (final group in soloGroups) {
      await collectKeys(group.collection('expenses'));
    }

    for (final key in receiptKeys) {
      try {
        await _gateway.deleteFile(key);
      } on OciGatewayException catch (e) {
        throw AccountException(
          'Não foi possível apagar um recibo da nuvem (${e.message}). '
          'Tente novamente.',
        );
      } on TimeoutException {
        throw const AccountException(
          'Tempo esgotado ao apagar recibos. Verifique a conexão.',
        );
      }
    }

    // 3) Grupos só seus: subcoleções primeiro (as regras dependem do doc do grupo).
    for (final group in soloGroups) {
      for (final sub in const ['expenses', 'payment_methods', 'settlements']) {
        await _deleteCollection(group.collection(sub));
      }
      await group.delete().timeout(const Duration(seconds: 30));
    }

    // 4) Dados pessoais.
    for (final sub in _userSubcollections) {
      await _deleteCollection(userDoc.collection(sub));
    }
    await userDoc.delete().timeout(const Duration(seconds: 30));

    // 5) Conta de autenticação.
    try {
      await user.delete();
    } on FirebaseAuthException catch (e) {
      throw AccountException(_mapAuthError(e));
    }

    // 6) Limpeza local (melhor esforço).
    await _clearLocalData();
  }

  Future<void> _deleteCollection(
    CollectionReference<Map<String, dynamic>> ref,
  ) async {
    while (true) {
      final snap = await ref.limit(_batchLimit).get();
      if (snap.docs.isEmpty) return;

      final batch = _firestore.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      try {
        await batch.commit().timeout(const Duration(seconds: 30));
      } on TimeoutException {
        throw const AccountException(
          'Tempo esgotado ao apagar dados. Verifique a conexão e tente de novo.',
        );
      }
    }
  }

  Future<void> _clearLocalData() async {
    try {
      if (!kIsWeb) {
        try {
          await GoogleSignIn.instance.signOut();
        } catch (_) {}
      }
      await _gateway.clearCache();

      final docs = await getApplicationDocumentsDirectory();
      final localReceipts = Directory('${docs.path}/receipts_local');
      if (await localReceipts.exists()) {
        await localReceipts.delete(recursive: true);
      }
      final queue = File('${docs.path}/receipt_sync_queue.json');
      if (await queue.exists()) await queue.delete();
    } catch (_) {
      // Limpeza local é opcional: a conta já foi apagada.
    }
  }

  String _mapAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'wrong-password':
      case 'invalid-credential':
        return 'Senha atual incorreta.';
      case 'weak-password':
        return 'A nova senha é fraca. Use pelo menos 6 caracteres.';
      case 'requires-recent-login':
        return 'Por segurança, confirme sua identidade novamente.';
      case 'email-already-in-use':
        return 'Este e-mail já está em uso por outra conta.';
      case 'invalid-email':
        return 'E-mail inválido.';
      case 'too-many-requests':
        return 'Muitas tentativas. Aguarde um pouco e tente de novo.';
      case 'network-request-failed':
        return 'Sem conexão com a internet.';
      default:
        return 'Erro de autenticação (${e.code}).';
    }
  }
}
