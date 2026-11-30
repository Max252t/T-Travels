import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/settlement_payment.dart';
import '../domain/settlements_repository.dart';
import '../domain/trip_settlements.dart';

class HttpSettlementsRepository implements SettlementsRepository {
  HttpSettlementsRepository(this._client, Uri baseUri, String tripId)
    : _tripUri =
          (baseUri.path.endsWith('/')
                  ? baseUri
                  : baseUri.replace(path: '${baseUri.path}/'))
              .resolveUri(
                Uri(pathSegments: ['api', 'v1', 'trips', tripId, '']),
              );

  final http.Client _client;
  final Uri _tripUri;

  @override
  Future<TripSettlements> load() async {
    final settlements =
        await _readConsistentPair() ?? await _readConsistentPair();
    if (settlements == null) {
      throw const FormatException('Balances and suggested transfers disagree');
    }
    return settlements;
  }

  Future<TripSettlements?> _readConsistentPair() async {
    // The balances snapshot and suggestions financial revision are independent.
    final (balancesResponse, suggestionsResponse) = await (
      _get('balances'),
      _get('settlements/suggestions'),
    ).wait;
    final snapshotRevision = _snapshotRevision(balancesResponse);
    final balances = (_decode(balancesResponse) as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map<ParticipantBalance>(
          (json) => (
            userId: json['user_id'] as String,
            name: json['name'] as String,
            amountKopecks: json['balance'] as int,
          ),
        )
        .toList();
    final names = {
      for (final balance in balances) balance.userId: balance.name,
    };
    final remaining = {
      for (final balance in balances) balance.userId: balance.amountKopecks,
    };
    final suggestions = _decode(suggestionsResponse) as Map<String, dynamic>;
    final transfers = <SuggestedTransfer>[];
    final transferItems = (suggestions['transfers'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
    // Applying the suggested transfers must clear every participant's balance.
    for (final json in transferItems) {
      final fromId = json['from_user_id'] as String;
      final toId = json['to_user_id'] as String;
      final amount = json['amount'] as int;
      final fromBalance = remaining[fromId];
      final toBalance = remaining[toId];
      if (fromBalance == null ||
          toBalance == null ||
          amount <= 0 ||
          fromBalance > -amount ||
          toBalance < amount) {
        return null;
      }
      remaining[fromId] = fromBalance + amount;
      remaining[toId] = toBalance - amount;
      transfers.add((
        fromUserId: fromId,
        toUserId: toId,
        fromName: names[fromId]!,
        toName: names[toId]!,
        amountKopecks: amount,
      ));
    }
    if (remaining.values.any((amount) => amount != 0)) return null;

    return TripSettlements(
      balances: balances,
      transfers: transfers,
      snapshotRevision: snapshotRevision,
      financialRevision: suggestions['revision'] as int,
      hasOpenDisputes: suggestions['has_open_disputes'] as bool,
      optimal: suggestions['optimal'] as bool,
    );
  }

  Future<http.Response> _get(String resource) async {
    final uri = _tripUri.resolve(resource);
    final response = await _send(http.Request('GET', uri));
    _expectStatus(response, uri, 200);
    return response;
  }

  @override
  Future<void> createPayment(
    SettlementPayment payment, {
    required String idempotencyKey,
  }) async {
    final uri = _tripUri.resolve('settlements');
    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..headers['Idempotency-Key'] = idempotencyKey
      ..body = jsonEncode({
        'to_user_id': payment.toUserId,
        'amount': payment.amountKopecks,
        'revision': payment.financialRevision,
        if (payment.acknowledgeDisputes) 'acknowledge_disputes': true,
      });
    final response = await _send(request);
    if (response.statusCode == 409) {
      switch (_errorCode(response)) {
        case 'SETTLEMENT_REVISION_CONFLICT':
        case 'SETTLEMENT_UNAVAILABLE':
        case 'DISPUTE_ACKNOWLEDGEMENT_REQUIRED':
          throw const SettlementRecommendationChanged();
      }
    }
    _expectStatus(response, uri, 201);
  }

  @override
  Future<SettlementHistoryPage> listHistory({
    required int limit,
    required int offset,
    required String snapshotRevision,
  }) async {
    final uri = _tripUri
        .resolve('settlements')
        .replace(
          queryParameters: {
            'limit': '$limit',
            'offset': '$offset',
            'revision': snapshotRevision,
          },
        );
    final response = await _send(http.Request('GET', uri));
    if (response.statusCode == 409 &&
        _errorCode(response) == 'SNAPSHOT_REVISION_CONFLICT') {
      throw const SettlementHistorySnapshotChanged();
    }
    _expectStatus(response, uri, 200);
    final revision = _snapshotRevision(response);
    if (revision != snapshotRevision) {
      throw const SettlementHistorySnapshotChanged();
    }
    final entries = (_decode(response) as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map<SettlementHistoryEntry>(
          (json) => (
            id: json['id'] as String,
            fromUserId: json['from_user_id'] as String,
            toUserId: json['to_user_id'] as String,
            amountKopecks: json['amount'] as int,
            createdAt: DateTime.parse(json['created_at'] as String),
          ),
        )
        .toList();
    return (entries: entries, snapshotRevision: revision);
  }

  Future<http.Response> _send(http.Request request) {
    request.followRedirects = false;
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
  }

  static void _expectStatus(http.Response response, Uri uri, int expected) {
    if (response.statusCode != expected) {
      throw http.ClientException(
        'Unexpected status ${response.statusCode}',
        uri,
      );
    }
  }

  static Object? _decode(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));

  static String _snapshotRevision(http.Response response) {
    final revision = response.headers['x-snapshot-revision'];
    if (revision == null || !RegExp(r'^[1-9]\d*$').hasMatch(revision)) {
      throw const FormatException('Missing or invalid X-Snapshot-Revision');
    }
    return revision;
  }

  static String? _errorCode(http.Response response) {
    try {
      final json = _decode(response);
      if (json case {'error': {'code': final String code}}) return code;
    } on FormatException {
      // A proxy can return a non-JSON error response.
    }
    return null;
  }
}
