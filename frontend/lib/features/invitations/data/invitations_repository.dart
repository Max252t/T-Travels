import 'dart:async';
import 'dart:convert';
import 'dart:io' show TlsException;

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../auth/domain/auth_failure.dart';
import '../../trips/domain/trip.dart';
import '../domain/trip_invitation.dart';

class InvitationsRepository {
  InvitationsRepository(this._client, this._baseUri);

  final http.Client _client;
  final Uri _baseUri;
  final _createKeys = <String, String>{};
  final _joinKeys = <String, String>{};

  Future<TripInvitation> create(String tripId) => _withKey(
    _createKeys,
    tripId,
    (key) => _post([tripId, 'invitations'], key, 201, TripInvitation.fromJson),
  );

  Future<Trip> join(String input) async {
    final code = input.trim().toUpperCase();
    if (!isInvitationCode(code)) throw const InvitationFailure('INVALID_CODE');
    return _withKey(
      _joinKeys,
      code,
      (key) => _post(['join'], key, 200, Trip.fromJson, body: {'code': code}),
    );
  }

  Future<T> _withKey<T>(
    Map<String, String> keys,
    String target,
    Future<T> Function(String key) send,
  ) async {
    // Until success, the previous request may have committed on the server.
    final key = keys.putIfAbsent(target, const Uuid().v4);
    final result = await send(key);
    if (keys[target] == key) keys.remove(target);
    return result;
  }

  Future<T> _post<T>(
    List<String> path,
    String key,
    int expectedStatus,
    T Function(Object?) parse, {
    Map<String, String>? body,
  }) async {
    final uri = _baseUri.resolveUri(
      Uri(pathSegments: ['api', 'v1', 'trips', ...path]),
    );
    final request = http.Request('POST', uri)
      ..headers['Idempotency-Key'] = key
      ..followRedirects = false;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.body = jsonEncode(body);
    }
    try {
      final response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != expectedStatus) throw _failure(response);
      return parse(jsonDecode(utf8.decode(response.bodyBytes)));
    } on TimeoutException {
      throw const InvitationFailure('NETWORK');
    } on http.ClientException {
      throw const InvitationFailure('NETWORK');
    } on TlsException {
      throw const InvitationFailure('NETWORK');
    } on AuthFailure catch (error) {
      throw InvitationFailure(error.code);
    } on FormatException {
      throw const InvitationFailure('INVALID_RESPONSE');
    } on TypeError {
      throw const InvitationFailure('INVALID_RESPONSE');
    }
  }

  InvitationFailure _failure(http.Response response) {
    try {
      if (jsonDecode(utf8.decode(response.bodyBytes)) case {
        'error': {'code': final String code},
      }) {
        return InvitationFailure(code);
      }
    } on FormatException {
      // An upstream error can return an empty body or HTML.
    }
    return InvitationFailure('HTTP_${response.statusCode}');
  }
}
