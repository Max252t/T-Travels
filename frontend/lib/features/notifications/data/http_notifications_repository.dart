import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../domain/notifications_repository.dart';
import '../domain/trip_notification.dart';

class HttpNotificationsRepository implements NotificationsRepository {
  HttpNotificationsRepository(this._client, Uri baseUri)
    : _baseUri = baseUri.path.endsWith('/')
          ? baseUri
          : baseUri.replace(path: '${baseUri.path}/');

  final http.Client _client;
  final Uri _baseUri;
  String? _readAllKey;
  Future<void>? _readAllRequest;

  Uri _uri([List<String> suffix = const []]) => _baseUri.resolveUri(
    Uri(pathSegments: ['api', 'v1', 'notifications', ...suffix]),
  );

  @override
  Future<List<TripNotification>> listNotifications({
    required int limit,
    required int offset,
  }) async {
    final uri = _uri().replace(
      queryParameters: {'limit': '$limit', 'offset': '$offset'},
    );
    final response = await _send(http.Request('GET', uri), 200);
    final items = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return [
      for (final item in items)
        TripNotification(
          id: item['id'] as String,
          tripId: item['trip_id'] as String,
          actorId: item['actor_id'] as String,
          eventType: item['event_type'] as String,
          createdAt: DateTime.parse(item['created_at'] as String),
          readAt: switch (item['read_at']) {
            final String date => DateTime.parse(date),
            null => null,
            _ => throw const FormatException('Invalid read_at'),
          },
        ),
    ];
  }

  @override
  Future<void> markRead(String id) async {
    await _send(http.Request('PATCH', _uri([id, 'read'])), 204);
  }

  @override
  bool get hasPendingReadAll => _readAllKey != null;

  @override
  Future<void> markAllRead() =>
      _readAllRequest ??= _sendReadAll().whenComplete(() {
        _readAllRequest = null;
      });

  Future<void> _sendReadAll() async {
    final request = http.Request('POST', _uri(['read-all']))
      ..headers['Idempotency-Key'] = (_readAllKey ??= const Uuid().v4());
    await _send(request, 204);
    _readAllKey = null;
  }

  Future<http.Response> _send(http.Request request, int expected) async {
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
}
