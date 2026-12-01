import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/dispute_attempt.dart';
import '../domain/disputes_repository.dart';
import '../domain/expense_dispute.dart';

class HttpDisputesRepository implements DisputesRepository {
  HttpDisputesRepository(
    this._client,
    Uri baseUri, {
    required String tripId,
    required String expenseId,
  }) : _expenseUri =
           (baseUri.path.endsWith('/')
                   ? baseUri
                   : baseUri.replace(path: '${baseUri.path}/'))
               .resolveUri(
                 Uri(
                   pathSegments: [
                     'api',
                     'v1',
                     'trips',
                     tripId,
                     'expenses',
                     expenseId,
                   ],
                 ),
               );

  final http.Client _client;
  final Uri _expenseUri;

  @override
  Future<ExpenseDispute?> load() async {
    final response = await _send(http.Request('GET', _expenseUri));
    if (response.statusCode != 200) throw _failure(response);
    final expense = _decode(response) as Map<String, dynamic>;
    final dispute = expense['dispute'] as Map<String, dynamic>?;
    return dispute == null ? null : _readDispute(dispute);
  }

  static ExpenseDispute _readDispute(Map<String, dynamic> dispute) {
    final resolvedAt = dispute['resolved_at'] as String?;
    return ExpenseDispute(
      id: dispute['id'] as String,
      expenseId: dispute['expense_id'] as String,
      authorId: dispute['created_by'] as String,
      reason: dispute['reason'] as String,
      createdAt: DateTime.parse(dispute['created_at'] as String),
      resolvedAt: resolvedAt == null ? null : DateTime.parse(resolvedAt),
    );
  }

  @override
  Future<ExpenseDispute?> open(OpenDisputeAttempt attempt) async {
    await _change(
      suffix: 'dispute',
      key: attempt.idempotencyKey,
      body: {'reason': attempt.reason},
      success: 201,
      raceStatus: 409,
      raceCode: 'EXPENSE_DISPUTE_OPEN',
    );
    return load();
  }

  @override
  Future<ExpenseDispute?> resolve(ResolveDisputeAttempt attempt) async {
    final response = await _change(
      suffix: 'dispute/resolve',
      key: attempt.idempotencyKey,
      body: {'dispute_id': attempt.disputeId},
      success: 200,
      raceStatus: 404,
      raceCode: 'DISPUTE_NOT_FOUND',
    );
    final current = await load();
    if (current != null || response.statusCode != 200) return current;
    return _readDispute(_decode(response) as Map<String, dynamic>);
  }

  Future<http.Response> _change({
    required String suffix,
    required String key,
    required Map<String, String> body,
    required int success,
    required int raceStatus,
    required String raceCode,
  }) async {
    final uri = Uri.parse('$_expenseUri/$suffix');
    final request = http.Request('POST', uri)
      ..headers['Content-Type'] = 'application/json; charset=utf-8'
      ..headers['Idempotency-Key'] = key
      ..body = jsonEncode(body);
    final response = await _send(request);
    if (response.statusCode == success ||
        (response.statusCode == raceStatus &&
            _errorCode(response) == raceCode)) {
      return response;
    }
    throw _failure(response);
  }

  Future<http.Response> _send(http.Request request) {
    request.followRedirects = false;
    return _client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
  }

  static DisputeFailure _failure(http.Response response) => DisputeFailure(
    response.statusCode == 403 &&
            _errorCode(response) == 'DISPUTE_AUTHOR_REQUIRED'
        ? DisputeFailureKind.authorRequired
        : DisputeFailureKind.requestFailed,
    statusCode: response.statusCode,
  );

  static String? _errorCode(http.Response response) {
    try {
      final json = _decode(response);
      if (json case {'error': {'code': final String code}}) {
        return code;
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static Object? _decode(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));
}
