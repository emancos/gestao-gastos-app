import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/group_repository.dart';
import '../data/settlement_repository.dart';
import '../domain/group.dart';
import '../domain/settlement.dart';

final groupRepositoryProvider = Provider<GroupRepository>((ref) {
  return GroupRepository();
});

final settlementRepositoryProvider = Provider<SettlementRepository>((ref) {
  return SettlementRepository();
});

final userGroupsProvider = StreamProvider<List<Group>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const []);

  return ref.watch(groupRepositoryProvider).watchUserGroups(user.uid);
});

final groupByIdProvider = StreamProvider.family<Group?, String>((ref, groupId) {
  return ref.watch(groupRepositoryProvider).watchGroup(groupId);
});

final groupSettlementsProvider =
    StreamProvider.family<List<Settlement>, String>((ref, groupId) {
      return ref
          .watch(settlementRepositoryProvider)
          .watchGroupSettlements(groupId);
    });
