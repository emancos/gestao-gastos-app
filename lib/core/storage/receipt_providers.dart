import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/expenses/presentation/expense_providers.dart';
import '../../features/settings/presentation/local_settings_providers.dart';
import 'oci_gateway_service.dart';
import 'receipt_processor.dart';
import 'receipt_sync_service.dart';

final receiptProcessorProvider = Provider<ReceiptProcessor>((ref) {
  return ReceiptProcessor(
    jpegQuality: () => ref.read(localSettingsProvider).receiptQuality,
  );
});

final ociGatewayServiceProvider = Provider<OciGatewayService>((ref) {
  return OciGatewayService();
});

final receiptSyncServiceProvider = Provider<ReceiptSyncService>((ref) {
  final service = ReceiptSyncService(
    gatewayService: ref.watch(ociGatewayServiceProvider),
    expenseRepository: ref.watch(expenseRepositoryProvider),
    uploadOnWifiOnly: () => ref.read(localSettingsProvider).uploadOnWifiOnly,
  );
  service.startListening();
  ref.onDispose(service.dispose);
  return service;
});

final pendingReceiptSyncCountProvider = StreamProvider<int>((ref) {
  final service = ref.watch(receiptSyncServiceProvider);
  return service.pendingCountStream;
});

/// Tamanho atual do cache de recibos (bytes), para a tela de Configurações.
final receiptCacheSizeProvider = FutureProvider.autoDispose<int>((ref) {
  return ref.watch(ociGatewayServiceProvider).cacheSizeInBytes();
});
