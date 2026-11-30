import 'dart:convert';

import 'package:http/http.dart' as http;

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
    // The balances snapshot and suggestions financial revision are independent.
    final (balancesJson, suggestionsJson) = await (
      _getJson('balances'),
      _getJson('settlements/suggestions'),
    ).wait;
    final balances = (balancesJson as List<dynamic>)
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
    final suggestions = suggestionsJson as Map<String, dynamic>;
    return TripSettlements(
      balances: balances,
      transfers: (suggestions['transfers'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map((json) => _readTransfer(json, names))
          .toList(),
      hasOpenDisputes: suggestions['has_open_disputes'] as bool,
      optimal: suggestions['optimal'] as bool,
    );
  }

  Future<Object?> _getJson(String resource) async {
    final uri = _tripUri.resolve(resource);
    final request = http.Request('GET', uri)..followRedirects = false;
    final response = await _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw http.ClientException(
        'Unexpected status ${response.statusCode}',
        uri,
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  static SuggestedTransfer _readTransfer(
    Map<String, dynamic> json,
    Map<String, String> names,
  ) {
    final fromName = names[json['from_user_id']];
    final toName = names[json['to_user_id']];
    if (fromName == null || toName == null) {
      throw const FormatException('Transfer participant missing from balances');
    }
    return (
      fromName: fromName,
      toName: toName,
      amountKopecks: json['amount'] as int,
    );
  }
}
