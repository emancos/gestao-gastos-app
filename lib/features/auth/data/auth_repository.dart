import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_sign_in/google_sign_in.dart';

import '../../../core/security/web_drive_token_cache.dart';

import '../../../core/security/personal_vault_service.dart';
import '../domain/app_user.dart';

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

class AuthRepository {
  AuthRepository({
    FirebaseAuth? firebaseAuth,
    FirebaseFirestore? firestore,
  })  : _auth = firebaseAuth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  CollectionReference<Map<String, dynamic>> get _usersCollection =>
      _firestore.collection('users');

  Stream<AppUser?> watchCurrentAppUser(String uid) {
    return _usersCollection.doc(uid).snapshots().map((doc) {
      if (!doc.exists) return null;
      return AppUser.fromFirestore(doc);
    });
  }

  Future<User> signInWithEmail({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const AuthFailure('Não foi possível obter os dados do usuário.');
      }

      await _ensureUserDocument(user);
      return user;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e));
    }
  }

  Future<User> registerWithEmail({
    required String name,
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        throw const AuthFailure('Não foi possível criar a conta.');
      }

      final cleanName = name.trim();
      await user.updateDisplayName(cleanName);
      await user.reload();

      await _ensureUserDocument(
        _auth.currentUser ?? user,
        overrideName: cleanName,
      );

      return _auth.currentUser ?? user;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e));
    }
  }

  /// Retorna `null` se o usuário cancelar a seleção da conta Google.
  Future<User?> signInWithGoogle() async {
    try {
      UserCredential userCredential;

      if (kIsWeb) {
        final provider = GoogleAuthProvider()
          ..addScope(WebDriveTokenCache.driveAppDataScope);
        userCredential = await _auth.signInWithPopup(provider);
        final cred = userCredential.credential;
        if (cred is OAuthCredential &&
            cred.accessToken != null &&
            cred.accessToken!.isNotEmpty) {
          WebDriveTokenCache.instance.save(
            token: cred.accessToken!,
            uid: userCredential.user?.uid,
            email: userCredential.user?.email,
          );
        }
      } else {
        // Fluxo atualizado para google_sign_in v7+
        final googleUser = await GoogleSignIn.instance.authenticate();
        final idToken = googleUser.authentication.idToken;

        if (idToken == null) {
          throw const AuthFailure(
            'Não foi possível validar o token da conta Google.',
          );
        }

        final credential = GoogleAuthProvider.credential(idToken: idToken);
        userCredential = await _auth.signInWithCredential(credential);
        WebDriveTokenCache.instance.saveAccount(
          googleUser,
          uid: userCredential.user?.uid,
        );
      }

      final user = userCredential.user;
      if (user != null) {
        await _ensureUserDocument(user);
      }
      return user;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        return null; // Usuário apenas fechou o seletor de contas
      }
      throw AuthFailure(
        'Erro ao entrar com Google (${e.code.name}): ${e.description ?? 'tente novamente.'}',
      );
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e));
    }
  }

  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseAuthError(e));
    }
  }

  Future<void> signOut() async {
    PersonalVaultSession.instance.lock();
    WebDriveTokenCache.instance.clear();
    if (!kIsWeb) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {
        // Ignora caso o usuário não tenha logado com Google
      }
    }
    await _auth.signOut();
  }

  /// Cria o documento `users/{uid}` na primeira vez ou atualiza dados básicos.
  Future<void> _ensureUserDocument(
    User user, {
    String? overrideName,
  }) async {
    final docRef = _usersCollection.doc(user.uid);
    final snapshot = await docRef.get();

    final resolvedName = overrideName ??
        ((user.displayName?.trim().isNotEmpty ?? false)
            ? user.displayName!.trim()
            : (user.email?.split('@').first ?? 'Usuário'));

    if (!snapshot.exists) {
      final appUser = AppUser(
        uid: user.uid,
        name: resolvedName,
        email: user.email ?? '',
        photoUrl: user.photoURL,
      );
      await docRef.set(appUser.toCreateMap());
    } else {
      await docRef.set(
        {
          'email': user.email ?? '',
          if (user.photoURL != null) 'photoUrl': user.photoURL,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }
  }

  String _mapFirebaseAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'invalid-email':
        return 'O e-mail informado não é válido.';
      case 'user-disabled':
        return 'Esta conta foi desativada.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'E-mail ou senha incorretos.';
      case 'email-already-in-use':
        return 'Já existe uma conta cadastrada com este e-mail.';
      case 'weak-password':
        return 'A senha deve ter pelo menos 6 caracteres.';
      case 'too-many-requests':
        return 'Muitas tentativas seguidas. Aguarde um momento e tente novamente.';
      case 'network-request-failed':
        return 'Sem conexão com a internet. Verifique sua rede para autenticar.';
      default:
        return e.message ?? 'Erro inesperado na autenticação (${e.code}).';
    }
  }
}