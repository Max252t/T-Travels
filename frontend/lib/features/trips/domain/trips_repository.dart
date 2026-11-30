import 'dart:typed_data';

import 'trip.dart';

abstract interface class TripsRepository {
  Future<List<Trip>> listTrips({required int limit, required int offset});

  Future<Trip> getTrip(String tripId);

  Future<Trip> createTrip(
    TripDetails details, {
    required String idempotencyKey,
  });

  Future<Uint8List> getCover(String tripId);

  Future<void> uploadCover(
    String tripId,
    TripCover cover, {
    required String idempotencyKey,
  });
}
