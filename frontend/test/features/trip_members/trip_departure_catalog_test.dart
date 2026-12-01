import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/features/trips/data/http_trips_repository.dart';
import 'package:t_travels/features/trips/presentation/trip_catalog.dart';

void main() {
  test('removes the selected trip even if the catalog refresh fails', () async {
    final refresh = Completer<http.Response>();
    var reads = 0;
    final catalog = TripCatalog(
      HttpTripsRepository(
        MockClient(
          (_) async =>
              ++reads == 1 ? _page(['departed', 'other']) : refresh.future,
        ),
        Uri.parse('https://example.test/'),
      ),
    );
    addTearDown(catalog.dispose);
    await catalog.refresh();

    final update = catalog.removeAndRefresh('departed');

    expect(catalog.trips.map((trip) => trip.id), ['other']);
    expect(catalog.selected?.id, 'other');
    refresh.complete(http.Response('', 503));
    await update;

    expect(catalog.failed, isTrue);
    expect(catalog.trips.map((trip) => trip.id), ['other']);
    expect(catalog.selected?.id, 'other');
  });

  test(
    'clears selection and ignores a refresh started before departure',
    () async {
      final stale = Completer<http.Response>();
      var reads = 0;
      final catalog = TripCatalog(
        HttpTripsRepository(
          MockClient(
            (_) async => switch (++reads) {
              1 => _page(['departed']),
              2 => stale.future,
              _ => _page([]),
            },
          ),
          Uri.parse('https://example.test/'),
        ),
      );
      addTearDown(catalog.dispose);
      await catalog.refresh();
      final pendingRefresh = catalog.refresh();

      await catalog.removeAndRefresh('departed');
      stale.complete(_page(['departed']));
      await pendingRefresh;

      expect(catalog.trips, isEmpty);
      expect(catalog.selected, isNull);
    },
  );
}

http.Response _page(List<String> ids) => http.Response(
  jsonEncode([
    for (final id in ids)
      {
        'id': id,
        'name': id,
        'destination': 'Омск',
        'start_date': '2027-01-17',
        'end_date': '2027-01-19',
        'budget': 0,
        'currency': 'RUB',
        'role': 'member',
      },
  ]),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
);
