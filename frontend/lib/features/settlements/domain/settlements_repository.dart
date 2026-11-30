import 'trip_settlements.dart';

abstract interface class SettlementsRepository {
  Future<TripSettlements> load();
}
