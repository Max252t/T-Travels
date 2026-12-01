import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../domain/expense_receipt.dart';
import '../domain/receipt_photo.dart';
import '../domain/receipts_repository.dart';

class HttpReceiptsRepository implements ReceiptsRepository {
  HttpReceiptsRepository(
    this._client,
    Uri baseUri, {
    required String tripId,
    required String expenseId,
  }) : _uri =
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
                     'receipt',
                   ],
                 ),
               );

  final http.Client _client;
  final Uri _uri;

  @override
  Future<Uint8List> download() async {
    final response = await _send(http.Request('GET', _uri), 200);
    return response.bodyBytes;
  }

  @override
  Future<ExpenseReceipt> upload(
    ReceiptPhoto photo, {
    required String idempotencyKey,
  }) async {
    final multipart = http.MultipartRequest('POST', _uri)
      ..files.add(
        http.MultipartFile.fromBytes(
          'file',
          photo.bytes,
          filename: photo.filename,
          contentType: MediaType.parse(photo.contentType),
        ),
      );
    // AuthenticatedClient can replay buffered requests after renewing the token.
    final body = await multipart.finalize().toBytes();
    final request = http.Request(multipart.method, multipart.url)
      ..headers.addAll(multipart.headers)
      ..headers['Idempotency-Key'] = idempotencyKey
      ..bodyBytes = body;
    final response = await _send(request, 201);
    final json =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return (
      contentType: json['content_type'] as String,
      sizeBytes: json['size_bytes'] as int,
      updatedAt: DateTime.parse(json['updated_at'] as String),
    );
  }

  @override
  Future<void> delete({required String idempotencyKey}) async {
    final request = http.Request('DELETE', _uri)
      ..headers['Idempotency-Key'] = idempotencyKey;
    await _send(request, 204);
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
