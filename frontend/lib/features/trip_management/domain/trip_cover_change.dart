import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../../trips/domain/trip.dart';
import 'trip_management_repository.dart';

class TripCoverChange {
  TripCoverChange.replace(TripCover cover)
    : _cover = TripCover(
        bytes: Uint8List.fromList(cover.bytes),
        filename: cover.filename,
        contentType: cover.contentType,
      );

  TripCoverChange.delete() : _cover = null;

  final TripCover? _cover;
  final _key = const Uuid().v4();
  bool _saved = false;

  Future<ManagedTrip> save(TripManagementRepository repository) async {
    if (!_saved) {
      final cover = _cover;
      if (cover == null) {
        await repository.deleteCover(idempotencyKey: _key);
      } else {
        await repository.replaceCover(cover, idempotencyKey: _key);
      }
      _saved = true;
    }
    return repository.loadTrip();
  }
}
