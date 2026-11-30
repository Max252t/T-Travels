import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../domain/trip.dart';
import '../domain/trips_repository.dart';

class HttpTripsRepository implements TripsRepository {
  HttpTripsRepository(this._client, Uri baseUri)
    : _baseUri = baseUri.path.endsWith('/')
          ? baseUri
          : baseUri.replace(path: '${baseUri.path}/');

  final http.Client _client;
  final Uri _baseUri;

  Uri _tripsUri([String? tripId, bool image = false]) => _baseUri.resolveUri(
    Uri(pathSegments: ['api', 'v1', 'trips', ?tripId, if (image) 'image']),
  );

  @override
  Future<List<Trip>> listTrips({
    required int limit,
    required int offset,
  }) async {
    final uri = _tripsUri().replace(
      queryParameters: {'limit': '$limit', 'offset': '$offset'},
    );
    final response = await _send(http.Request('GET', uri), 200);
    return (_decode(response) as List<Object?>).map(_readTrip).toList();
  }

  @override
  Future<Trip> getTrip(String tripId) async {
    final response = await _send(http.Request('GET', _tripsUri(tripId)), 200);
    return _readTrip(_decode(response));
  }

  @override
  Future<Trip> createTrip(
    TripDetails details, {
    required String idempotencyKey,
  }) async {
    final request = http.Request('POST', _tripsUri())
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..headers['Idempotency-Key'] = idempotencyKey
      ..body = jsonEncode({
        'name': details.name,
        'destination': details.destination,
        'start_date': _encodeDate(details.startDate),
        'end_date': _encodeDate(details.endDate),
        'budget': details.budgetKopecks,
      });
    return _readTrip(_decode(await _send(request, 201)));
  }

  @override
  Future<Uint8List> getCover(String tripId) async {
    final response = await _send(
      http.Request('GET', _tripsUri(tripId, true)),
      200,
    );
    return response.bodyBytes;
  }

  @override
  Future<void> uploadCover(
    String tripId,
    TripCover cover, {
    required String idempotencyKey,
  }) async {
    final multipart = http.MultipartRequest('PUT', _tripsUri(tripId, true))
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          cover.bytes,
          filename: cover.filename,
          contentType: MediaType.parse(cover.contentType),
        ),
      );
    // The session client can replay a buffered request after renewing the session.
    final body = await multipart.finalize().toBytes();
    final request = http.Request(multipart.method, multipart.url)
      ..headers.addAll(multipart.headers)
      ..headers['Idempotency-Key'] = idempotencyKey
      ..bodyBytes = body;
    await _send(request, 204);
  }

  Future<http.Response> _send(http.BaseRequest request, int expected) async {
    request.followRedirects = false;
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != expected) {
      throw http.ClientException(
        'Unexpected status ${response.statusCode}',
        request.url,
      );
    }
    return response;
  }

  static Object? _decode(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));

  static Trip _readTrip(Object? value) {
    final json = value as Map<String, dynamic>;
    return Trip(
      id: json['id'] as String,
      details: (
        name: json['name'] as String,
        destination: json['destination'] as String,
        startDate: DateTime.parse(json['start_date'] as String),
        endDate: DateTime.parse(json['end_date'] as String),
        budgetKopecks: json['budget'] as int,
      ),
      currency: json['currency'] as String,
      role: json['role'] as String,
      hasCover: (json['image_url'] as String?)?.isNotEmpty ?? false,
    );
  }

  static String _encodeDate(DateTime date) =>
      date.toIso8601String().split('T').first;
}
