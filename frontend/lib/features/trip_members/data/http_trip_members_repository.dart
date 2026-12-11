import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../domain/trip_member.dart';
import '../domain/trip_members_repository.dart';

class HttpTripMembersRepository implements TripMembersRepository {
  HttpTripMembersRepository(this._client, Uri baseUri, String tripId)
    : _baseUri = baseUri.path.endsWith('/')
          ? baseUri
          : baseUri.replace(path: '${baseUri.path}/'),
      _tripId = tripId;

  static const _pageSize = 100;
  static final _revisionPattern = RegExp(r'^[1-9]\d*$');

  final http.Client _client;
  final Uri _baseUri;
  final String _tripId;

  Uri _tripUri(List<String> segments) => _baseUri.resolveUri(
    Uri(pathSegments: ['api', 'v1', 'trips', _tripId, ...segments]),
  );

  @override
  Future<List<TripMember>> listMembers() async {
    try {
      return await _readMembers();
    } on _SnapshotChanged {
      return _readMembers();
    }
  }

  Future<List<TripMember>> _readMembers() async {
    final members = <TripMember>[];
    String? revision;
    while (true) {
      final uri = _tripUri(['members']).replace(
        queryParameters: {
          'limit': '$_pageSize',
          'offset': '${members.length}',
          'revision': ?revision,
        },
      );
      final response = await _send(http.Request('GET', uri));
      if (response.statusCode == 409) throw const _SnapshotChanged();
      _expectStatus(response, 200);
      final pageRevision = response.headers['x-snapshot-revision'];
      if (pageRevision == null || !_revisionPattern.hasMatch(pageRevision)) {
        throw const FormatException('Missing or invalid X-Snapshot-Revision');
      }
      if (revision != null && pageRevision != revision) {
        throw const _SnapshotChanged();
      }
      revision ??= pageRevision;
      final page = _decode(response) as List<Object?>;
      members.addAll(page.map(TripMember.fromJson));
      if (page.length < _pageSize) return List.unmodifiable(members);
    }
  }

  @override
  Future<Map<String, int>> listBalances() async {
    final response = await _send(http.Request('GET', _tripUri(['balances'])));
    _expectStatus(response, 200);
    final items = (_decode(response) as List<Object?>)
        .cast<Map<String, dynamic>>();
    return {
      for (final item in items)
        item['user_id'] as String: item['balance'] as int,
    };
  }

  @override
  Future<Uint8List?> getAvatar(TripMember member) async {
    final path = member.avatarPath;
    if (path == null || path.isEmpty) return null;
    final relative = Uri.tryParse(path);
    if (relative == null || relative.hasScheme || relative.hasAuthority) {
      return null;
    }
    // The API publishes root-relative resource paths. Keep the configured
    // API prefix so the authorized client can attach and refresh the token.
    final uri = _baseUri.resolve(
      path.startsWith('/') ? path.substring(1) : path,
    );
    final memberAvatar = _baseUri.resolveUri(
      Uri(pathSegments: ['api', 'v1', 'users', member.userId, 'avatar']),
    );
    if (uri != memberAvatar) return null;
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode == 404) return null;
    _expectStatus(response, 200);
    return response.bodyBytes;
  }

  @override
  Future<void> leave({required String idempotencyKey}) =>
      _mutate('POST', ['leave'], idempotencyKey);

  @override
  Future<void> removeMember(String userId, {required String idempotencyKey}) =>
      _mutate('DELETE', ['members', userId], idempotencyKey);

  Future<void> _mutate(String method, List<String> segments, String key) async {
    final request = http.Request(method, _tripUri(segments))
      ..headers['Idempotency-Key'] = key;
    _expectStatus(await _send(request), 204);
  }

  Future<http.Response> _send(http.Request request) {
    request.followRedirects = false;
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
  }

  static void _expectStatus(http.Response response, int expected) {
    if (response.statusCode == expected) return;
    String? code;
    if (response.statusCode >= 400 && response.statusCode < 500) {
      try {
        if (_decode(response) case {
          'error': {'code': final String errorCode},
        }) {
          code = errorCode;
        }
      } on FormatException {
        // The proxy may return an error without the API envelope.
      }
    }
    throw TripMembersRequestFailure(response.statusCode, code: code);
  }

  static Object? _decode(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));
}

class _SnapshotChanged implements Exception {
  const _SnapshotChanged();
}
