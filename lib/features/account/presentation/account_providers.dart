import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/receipt_providers.dart';
import '../data/account_repository.dart';

final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  return AccountRepository(gateway: ref.watch(ociGatewayServiceProvider));
});
