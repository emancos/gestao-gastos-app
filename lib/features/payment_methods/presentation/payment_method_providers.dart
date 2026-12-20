import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/payment_method_repository.dart';
import '../domain/payment_method.dart';

final paymentMethodRepositoryProvider = Provider<PaymentMethodRepository>((
  ref,
) {
  return PaymentMethodRepository();
});

final paymentMethodsProvider = StreamProvider<List<PaymentMethod>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const []);

  return ref.watch(paymentMethodRepositoryProvider).watchAll(user.uid);
});

final groupPaymentMethodsProvider =
    StreamProvider.family<List<PaymentMethod>, String>((ref, groupId) {
      return ref.watch(paymentMethodRepositoryProvider).watchGroupAll(groupId);
    });
