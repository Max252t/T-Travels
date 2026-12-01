import '../../trips/domain/trip.dart';

typedef ManagedTrip = ({Trip trip, int version});

typedef TripBudget = ({
  int budgetKopecks,
  int spentKopecks,
  int remainingKopecks,
  String currency,
});

abstract interface class TripManagementRepository {
  Future<ManagedTrip> loadTrip();
  Future<TripBudget> loadBudget();

  Future<ManagedTrip> updateTrip(
    Map<String, Object> patch, {
    required String idempotencyKey,
  });

  Future<void> replaceCover(TripCover cover, {required String idempotencyKey});

  Future<void> deleteCover({required String idempotencyKey});
}

class TripVersionConflict implements Exception {
  const TripVersionConflict();
}
