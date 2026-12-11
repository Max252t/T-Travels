import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../trips/domain/trip.dart';
import 'trip_management_repository.dart';

enum TripEditResult { saved, unchanged, reviewConflict }

class TripEditDraft {
  TripEditDraft(this._repository, this._current)
    : details = _current.trip.details;

  final TripManagementRepository _repository;
  final _keys = <String, String>{};
  ManagedTrip _current;
  bool _needsRefresh = false;

  TripDetails details;
  ManagedTrip get current => _current;

  Future<TripEditResult> save() async {
    if (_needsRefresh) return _refreshAfterConflict();
    final baseline = _current.trip.details;
    final edited = details;
    final patch = <String, Object>{
      'version': _current.version,
      if (edited.name != baseline.name) 'name': edited.name,
      if (edited.destination != baseline.destination)
        'destination': edited.destination,
      if (edited.startDate != baseline.startDate)
        'start_date': _encodeDate(edited.startDate),
      if (edited.endDate != baseline.endDate)
        'end_date': _encodeDate(edited.endDate),
      if (edited.budgetKopecks != baseline.budgetKopecks)
        'budget': edited.budgetKopecks,
    };
    if (patch.length == 1) return TripEditResult.unchanged;
    final key = _keys.putIfAbsent(jsonEncode(patch), const Uuid().v4);
    try {
      _current = await _repository.updateTrip(patch, idempotencyKey: key);
    } on TripVersionConflict {
      _needsRefresh = true;
      return _refreshAfterConflict();
    }
    details = _current.trip.details;
    _keys.clear();
    return TripEditResult.saved;
  }

  Future<TripEditResult> _refreshAfterConflict() async {
    final fresh = await _repository.loadTrip();
    final baseline = _current.trip.details;
    final server = fresh.trip.details;
    final edited = details;
    details = (
      name: edited.name == baseline.name ? server.name : edited.name,
      destination: edited.destination == baseline.destination
          ? server.destination
          : edited.destination,
      startDate: edited.startDate == baseline.startDate
          ? server.startDate
          : edited.startDate,
      endDate: edited.endDate == baseline.endDate
          ? server.endDate
          : edited.endDate,
      budgetKopecks: edited.budgetKopecks == baseline.budgetKopecks
          ? server.budgetKopecks
          : edited.budgetKopecks,
    );
    _current = fresh;
    _needsRefresh = false;
    _keys.clear();
    return TripEditResult.reviewConflict;
  }

  static String _encodeDate(DateTime date) =>
      date.toIso8601String().split('T').first;
}
