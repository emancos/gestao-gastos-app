import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/app_settings.dart';

/// Lê e grava as preferências sincronizadas do usuário
/// (campo `settings` em `users/{uid}`).
class SettingsRepository {
  SettingsRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _userDoc(String userId) {
    return _firestore.collection('users').doc(userId);
  }

  /// Observa as configurações do usuário. Contas sem o campo `settings`
  /// recebem os valores padrão.
  Stream<AppSettings> watchSettings(String userId) {
    return _userDoc(userId).snapshots().map((doc) {
      final raw = doc.data()?['settings'];
      return AppSettings.fromMap(
        raw is Map ? Map<String, dynamic>.from(raw) : null,
      );
    });
  }

  /// Salva todas as configurações de forma imediata (Offline-First).
  /// Usa `merge` para preservar os demais campos do documento do usuário.
  void saveSettings({required String userId, required AppSettings settings}) {
    unawaited(
      _userDoc(userId).set({
        'settings': settings.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }
}
