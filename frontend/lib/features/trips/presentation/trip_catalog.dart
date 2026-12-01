import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../domain/trip.dart';
import '../domain/trip_creation_draft.dart';
import '../domain/trips_repository.dart';
import 'create_trip_screen.dart';

/// The trip list and selection live for one signed-in session.
class TripCatalog extends ChangeNotifier {
  TripCatalog(this.repository);

  static const _pageSize = 20;
  final TripsRepository repository;
  List<Trip> trips = [];
  String? _selectedId;
  int _offset = 0;
  int _generation = 0;
  int coverRevision = 0;
  bool hasMore = false;
  bool loading = true;
  bool loadingMore = false;
  bool failed = false;
  bool moreFailed = false;
  bool _disposed = false;
  TripCreationDraft _draft = TripCreationDraft();

  bool get hasPendingCreation => _draft.details != null;
  Trip? get selected =>
      trips.where((trip) => trip.id == _selectedId).firstOrNull;

  void select(Trip trip) {
    if (_selectedId == trip.id) return;
    _selectedId = trip.id;
    notifyListeners();
  }

  void applyTripUpdate(Trip trip) {
    if (_disposed) return;
    trips = [for (final item in trips) item.id == trip.id ? trip : item];
    coverRevision++;
    // Supersede any catalog read that began before the mutation completed.
    if (loading || loadingMore) {
      refresh();
    } else {
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    final generation = ++_generation;
    loading = true;
    loadingMore = failed = moreFailed = false;
    notifyListeners();
    try {
      final fresh = <String, Trip>{};
      var offset = 0;
      late bool hasNextPage;
      // The selected trip can be outside the first page after a refresh.
      do {
        final page = await repository.listTrips(
          limit: _pageSize,
          offset: offset,
        );
        if (_disposed || generation != _generation) return;
        fresh.addEntries(page.map((trip) => MapEntry(trip.id, trip)));
        offset += page.length;
        hasNextPage = page.length == _pageSize;
      } while (hasNextPage &&
          _selectedId != null &&
          !fresh.containsKey(_selectedId));

      trips = fresh.values.toList();
      if (!fresh.containsKey(_selectedId)) _selectedId = trips.firstOrNull?.id;
      _offset = offset;
      hasMore = hasNextPage;
      coverRevision++;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      failed = true;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> loadMore() async {
    if (loading || loadingMore || failed || !hasMore) return;
    final generation = _generation;
    loadingMore = true;
    moreFailed = false;
    notifyListeners();
    try {
      final page = await repository.listTrips(
        limit: _pageSize,
        offset: _offset,
      );
      if (_disposed || generation != _generation) return;
      trips = {
        for (final trip in [...trips, ...page]) trip.id: trip,
      }.values.toList();
      _offset += page.length;
      hasMore = page.length == _pageSize;
    } catch (_) {
      if (_disposed || generation != _generation) return;
      moreFailed = true;
    }
    loadingMore = false;
    notifyListeners();
  }

  Future<void> openCreate(
    BuildContext context, {
    bool startOver = false,
    ImagePicker? imagePicker,
  }) async {
    if (startOver) _draft = TripCreationDraft();
    Trip? created;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CreateTripScreen(
          repository: repository,
          draft: _draft,
          imagePicker: imagePicker,
          onCreated: (trip) => created = trip,
        ),
      ),
    );
    if (_disposed) return;
    if (created case final trip?) {
      _draft = TripCreationDraft();
      await selectAndRefresh(trip);
    } else {
      await refresh();
    }
  }

  Future<void> selectAndRefresh(Trip trip) {
    trips = [trip, ...trips.where((item) => item.id != trip.id)];
    _selectedId = trip.id;
    return refresh();
  }

  Future<void> removeAndRefresh(String tripId) {
    trips = trips.where((trip) => trip.id != tripId).toList();
    if (_selectedId == tripId) _selectedId = trips.firstOrNull?.id;
    return refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
