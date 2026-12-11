import 'settlement_payment.dart';
import 'trip_settlements.dart';

class SettlementRecommendationChanged implements Exception {
  const SettlementRecommendationChanged();
}

class SettlementHistorySnapshotChanged implements Exception {
  const SettlementHistorySnapshotChanged();
}

abstract interface class SettlementsRepository {
  Future<TripSettlements> load();

  Future<void> createPayment(
    SettlementPayment payment, {
    required String idempotencyKey,
  });

  Future<SettlementHistoryPage> listHistory({
    required int limit,
    required int offset,
    required String snapshotRevision,
  });
}
