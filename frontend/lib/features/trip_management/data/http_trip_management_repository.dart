import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../trips/data/http_trips_repository.dart';
import '../../trips/domain/trip.dart';
import '../domain/trip_management_repository.dart';

class HttpTripManagementRepository implements TripManagementRepository {
  HttpTripManagementRepository(this._client, Uri baseUri, this._tripId)
    : _trips = HttpTripsRepository(_client, baseUri),
      _baseUri = baseUri.path.endsWith('/')
          ? baseUri
          : baseUri.replace(path: '${baseUri.path}/');

  final http.Client _client;
  final HttpTripsRepository _trips;
  final Uri _baseUri;
  final String _tripId;

  Uri _uri([String? suffix]) => _baseUri.resolveUri(
    Uri(pathSegments: ['api', 'v1', 'trips', _tripId, ?suffix]),
  );

  @override
  Future<ManagedTrip> loadTrip() async {
    return _decodeTrip(await _send(http.Request('GET', _uri()), 200));
  }

  @override
  Future<TripBudget> loadBudget() async {
    final json = _decode(
      await _send(http.Request('GET', _uri('budget')), 200),
    ) as Map<String, dynamic>;
    return (
      budgetKopecks: json['budget'] as int,
      spentKopecks: json['spent'] as int,
      remainingKopecks: json['remaining'] as int,
      currency: json['currency'] as String,
    );
  }

  @override
  Future<ManagedTrip> updateTrip(
    Map<String, Object> patch, {
    required String idempotencyKey,
  }) async {
    final request = http.Request('PATCH', _uri())
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..headers['Idempotency-Key'] = idempotencyKey
      ..body = jsonEncode(patch);
    return _decodeTrip(await _send(request, 200));
  }

  @override
  Future<void> replaceCover(
    TripCover cover, {
    required String idempotencyKey,
  }) => _trips.uploadCover(_tripId, cover, idempotencyKey: idempotencyKey);

  @override
  Future<void> deleteCover({required String idempotencyKey}) async {
    final request = http.Request('DELETE', _uri('image'))
      ..headers['Idempotency-Key'] = idempotencyKey;
    await _send(request, 204);
  }

  Future<http.Response> _send(http.Request request, int expected) async {
    request.followRedirects = false;
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == expected) return response;
    if (request.method == 'PATCH' &&
        response.statusCode == 409 &&
        _isVersionConflict(response)) {
      throw const TripVersionConflict();
    }
    throw http.ClientException(
      'Unexpected status ${response.statusCode}',
      request.url,
    );
  }

  static bool _isVersionConflict(http.Response response) {
    try {
      return switch (_decode(response)) {
        {'error': {'code': 'VERSION_CONFLICT'}} => true,
        _ => false,
      };
    } on FormatException {
      return false;
    }
  }

  static Object? _decode(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));

  static ManagedTrip _decodeTrip(http.Response response) {
    final json = _decode(response) as Map<String, dynamic>;
    return (trip: Trip.fromJson(json), version: json['version'] as int);
  }
}
