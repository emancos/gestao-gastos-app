import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/backup/google_drive_backup_service.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';

void main() {
  group('ExpenseDeletionRequest (consenso unânime em grupo)', () {
    test('exige aprovação de todos os membros reais do grupo', () {
      const members = ['u1', 'u2', 'u3'];
      const req = ExpenseDeletionRequest(
        requestedBy: 'u1',
        approvals: {'u1'},
        scope: 'single',
      );

      expect(req.isApprovedBy('u1'), isTrue);
      expect(req.isApprovedBy('u2'), isFalse);
      expect(req.isUnanimouslyApproved(members), isFalse);
      expect(req.pendingMemberIds(members), ['u2', 'u3']);

      final afterU2 = req.withApproval('u2');
      expect(afterU2.isUnanimouslyApproved(members), isFalse);
      expect(afterU2.pendingMemberIds(members), ['u3']);

      final afterU3 = afterU2.withApproval('u3');
      expect(afterU3.isUnanimouslyApproved(members), isTrue);
      expect(afterU3.pendingMemberIds(members), isEmpty);
    });

    test('fromMap e toMap preservam solicitante, aprovações e escopo', () {
      final ts = DateTime(2026, 12, 25, 11, 0);
      final req = ExpenseDeletionRequest(
        requestedBy: 'u1',
        approvals: const {'u1', 'u2'},
        scope: 'all',
        requestedAt: ts,
      );

      final restored = ExpenseDeletionRequest.fromMap(req.toMap());
      expect(restored.requestedBy, 'u1');
      expect(restored.approvals, {'u1', 'u2'});
      expect(restored.scope, 'all');
      expect(restored.requestedAt, ts);
    });
  });

  group('GoogleDriveBackupService serialização de valores Firestore', () {
    test('preserva Timestamp, listas e mapas aninhados no round-trip JSON', () {
      final date = Timestamp.fromDate(DateTime.utc(2026, 12, 25, 14, 30));
      final input = <String, dynamic>{
        'title': 'Supermercado',
        'totalAmountInCents': 18500,
        'date': date,
        'nested': {
          'paidAt': date,
          'items': [1, 'a', date],
        },
      };

      final encoded = GoogleDriveBackupService.encodeFirestoreValue(input);
      expect(encoded['date'], {'__ts': date.millisecondsSinceEpoch});

      final decoded =
          GoogleDriveBackupService.decodeFirestoreValue(encoded)
              as Map<String, dynamic>;
      expect(decoded['title'], 'Supermercado');
      expect(decoded['totalAmountInCents'], 18500);
      expect(decoded['date'], date);
      expect((decoded['nested'] as Map)['paidAt'], date);
      expect(((decoded['nested'] as Map)['items'] as List)[2], date);
    });
  });
}
