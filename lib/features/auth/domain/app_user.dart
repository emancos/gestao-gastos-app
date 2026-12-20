import 'package:cloud_firestore/cloud_firestore.dart';

class AppUser {
  const AppUser({
    required this.uid,
    required this.name,
    required this.email,
    this.photoUrl,
    this.defaultCurrency = 'BRL',
    this.monthlySalaryInCents,
    this.createdAt,
  });

  final String uid;
  final String name;
  final String email;
  final String? photoUrl;
  final String defaultCurrency;
  final int? monthlySalaryInCents;
  final DateTime? createdAt;

  factory AppUser.fromFirestore(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? {};
    final createdAtTimestamp = data['createdAt'];

    return AppUser(
      uid: doc.id,
      name: (data['name'] as String?)?.trim().isNotEmpty == true
          ? data['name'] as String
          : 'Usuário',
      email: (data['email'] as String?) ?? '',
      photoUrl: data['photoUrl'] as String?,
      defaultCurrency: (data['defaultCurrency'] as String?) ?? 'BRL',
      monthlySalaryInCents: (data['monthlySalaryInCents'] as num?)?.toInt(),
      createdAt: createdAtTimestamp is Timestamp
          ? createdAtTimestamp.toDate()
          : null,
    );
  }

  Map<String, dynamic> toCreateMap() {
    return {
      'name': name,
      'email': email,
      'photoUrl': photoUrl,
      'defaultCurrency': defaultCurrency,
      'monthlySalaryInCents': monthlySalaryInCents,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }
}