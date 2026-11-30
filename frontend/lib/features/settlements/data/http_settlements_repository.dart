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
    final settlements =
        await _readConsistentPair() ?? await _readConsistentPair();
    if (settlements == null) {
      throw const FormatException('Balances and suggested transfers disagree');
    }
    return settlements;
  }

  Future<TripSettlements?> _readConsistentPair() async {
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
    final remaining = {
      for (final balance in balances) balance.userId: balance.amountKopecks,
    };
    final suggestions = suggestionsJson as Map<String, dynamic>;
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
        fromName: names[fromId]!,
        toName: names[toId]!,
        amountKopecks: amount,
      ));
    }
    if (remaining.values.any((amount) => amount != 0)) return null;

    return TripSettlements(
      balances: balances,
      transfers: transfers,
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
}
