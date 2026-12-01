import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:t_travels/features/auth/application/auth_session.dart';
import 'package:t_travels/features/receipts/application/receipt_controller.dart';
import 'package:t_travels/features/receipts/data/http_receipts_repository.dart';
import 'package:t_travels/features/receipts/data/receipt_photo_picker.dart';
import 'package:t_travels/features/receipts/domain/expense_receipt.dart';
import 'package:t_travels/features/receipts/domain/receipt_photo.dart';

import '../../auth_test_support.dart';

const _receiptPath = '/api/v1/trips/trip-1/expenses/expense-1/receipt';
const _date = '2026-12-01T10:00:00Z';
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8'
  '/x8AAwMCAO+jRuoAAAAASUVORK5CYII=',
);

void main() {
  test(
    'posts one multipart file and retries the same logical upload',
    () async {
      final stored = <String, Uint8List>{};
      final keys = <String>[];
      final methods = <String>[];
      final deletes = <String>[];
      var receiptWrites = 0;
      final session = testSession(store: MemoryTokenStore(initialTokens), (
        request,
      ) async {
        if (request.url.path == '/api/v1/users/me') {
          return jsonResponse(200, testUser);
        }
        expect(request.url.path, _receiptPath);
        expect(request.headers['authorization'], 'Bearer first-access');
        expect(request.followRedirects, isFalse);
        methods.add(request.method);
        switch (request.method) {
          case 'POST':
            final key = request.headers['idempotency-key']!;
            keys.add(key);
            final photo = await _multipartPhoto(request);
            if (!stored.containsKey(key)) {
              stored[key] = photo;
              receiptWrites++;
              if (receiptWrites == 1) {
                throw http.ClientException('Lost the response', request.url);
              }
            }
            expect(stored[key], photo);
            return jsonResponse(201, {
              'content_type': 'image/png',
              'size_bytes': photo.length,
              'updated_at': _date,
            });
          case 'GET':
            expect(request.bodyBytes, isEmpty);
            return http.Response.bytes(
              stored.values.last,
              200,
              headers: {
                'content-type': 'image/png',
                'cache-control': 'no-store',
              },
            );
          case 'DELETE':
            deletes.add(request.headers['idempotency-key']!);
            expect(request.bodyBytes, isEmpty);
            if (deletes.length == 1) {
              stored.clear();
              throw http.ClientException('Lost the response', request.url);
            }
            return noContent();
          default:
            fail('Unexpected HTTP method ${request.method}');
        }
      });
      addTearDown(session.dispose);
      await session.restore();
      expect(session.phase, SessionPhase.signedIn);

      final controller = ReceiptController(
        _repository(session.client),
        initialReceipt: null,
        canEdit: true,
      );
      addTearDown(controller.dispose);

      final bytes = Uint8List.fromList(_png);
      final firstPhoto = await ReceiptPhoto.read(
        bytes,
        (_) async => (width: 1, height: 1),
      );
      controller.selectPhoto(firstPhoto);
      final firstUpload = controller.upload();
      expect(controller.action, ReceiptAction.upload);
      await expectLater(firstUpload, throwsA(isA<http.ClientException>()));
      bytes[10] ^= 0xff;
      expect(controller.selectedPhoto, same(firstPhoto));
      expect(controller.receipt, isNull);
      expect(controller.action, isNull);

      await controller.upload();
      expect(keys, hasLength(2));
      expect(keys[1], keys[0]);
      expect(receiptWrites, 1);
      expect(controller.selectedPhoto, isNull);
      expect(controller.receipt, (
        contentType: 'image/png',
        sizeBytes: _png.length,
        updatedAt: DateTime.parse(_date),
      ));
      expect(stored.values.single, _png);
      expect(await controller.download(), _png);

      controller.selectPhoto(firstPhoto);
      await controller.upload();
      expect(keys.last, isNot(keys.first));
      expect(receiptWrites, 2);

      await expectLater(
        controller.delete(),
        throwsA(isA<http.ClientException>()),
      );
      expect(controller.receipt, isNotNull);
      await controller.delete();
      expect(deletes, [deletes.first, deletes.first]);
      expect(controller.receipt, isNull);
      expect(methods, ['POST', 'POST', 'GET', 'POST', 'DELETE', 'DELETE']);
    },
  );

  test(
    'replays the buffered multipart after renewing the Bearer token',
    () async {
      http.Request? expiredRequest;
      final session = testSession(store: MemoryTokenStore(initialTokens), (
        request,
      ) async {
        switch (request.url.path) {
          case '/api/v1/users/me':
            return jsonResponse(200, testUser);
          case '/api/v1/auth/refresh':
            return tokenResponse(rotatedTokens);
          case _receiptPath:
            if (request.headers['authorization'] == 'Bearer first-access') {
              expiredRequest = request;
              return errorResponse(401, 'UNAUTHORIZED');
            }
            expect(request.headers['authorization'], 'Bearer new-access');
            expect(
              request.headers['idempotency-key'],
              expiredRequest!.headers['idempotency-key'],
            );
            expect(
              request.headers['content-type'],
              expiredRequest!.headers['content-type'],
            );
            expect(request.bodyBytes, expiredRequest!.bodyBytes);
            expect(await _multipartPhoto(request), _png);
            return jsonResponse(201, {
              'content_type': 'image/png',
              'size_bytes': _png.length,
              'updated_at': _date,
            });
          default:
            fail('Unexpected path ${request.url.path}');
        }
      });
      addTearDown(session.dispose);
      await session.restore();
      final photo = await ReceiptPhoto.read(
        _png,
        (_) async => (width: 1, height: 1),
      );
      final receipt = await _repository(
        session.client,
      ).upload(photo, idempotencyKey: 'ad96b4a1-e82d-48d3-83ea-0bd709ec50a5');
      expect(receipt.sizeBytes, _png.length);
    },
  );

  test('allows a read-only participant to download without mutating', () async {
    final factory = testSession(store: MemoryTokenStore(initialTokens), (
      request,
    ) async {
      if (request.url.path == '/api/v1/users/me') {
        return jsonResponse(200, testUser);
      }
      expect(request.url.path, _receiptPath);
      expect(request.method, 'GET');
      expect(request.headers['authorization'], 'Bearer first-access');
      return http.Response.bytes(_png, 200);
    });
    addTearDown(factory.dispose);
    await factory.restore();

    final controller = ReceiptController(
      _repository(factory.client),
      initialReceipt: (
        contentType: 'image/png',
        sizeBytes: _png.length,
        updatedAt: DateTime.parse(_date),
      ),
      canEdit: false,
    );
    addTearDown(controller.dispose);
    final photo = await ReceiptPhoto.read(
      _png,
      (_) async => (width: 1, height: 1),
    );

    expect(await controller.download(), _png);
    expect(() => controller.selectPhoto(photo), throwsStateError);
    await expectLater(controller.upload(), throwsStateError);
    await expectLater(controller.delete(), throwsStateError);
  });

  test('image limits include the boundary and check both dimensions', () async {
    final file = Uint8List(maxReceiptBytes)..setAll(0, _png);
    expect(
      (await ReceiptPhoto.read(
        file,
        (_) async => (width: 4000, height: 3000),
      )).bytes.length,
      maxReceiptBytes,
    );
    for (final (width, height) in [(4097, 1), (1, 4097), (4001, 3000)]) {
      await expectLater(
        ReceiptPhoto.read(_png, (_) async => (width: width, height: height)),
        throwsA(_invalid(ReceiptPhotoProblem.dimensions)),
      );
    }
    await expectLater(
      ReceiptPhoto.read(
        Uint8List(maxReceiptBytes + 1),
        (_) async => fail('The large file reached the decoder'),
      ),
      throwsA(_invalid(ReceiptPhotoProblem.tooLarge)),
    );
    await expectLater(
      ReceiptPhoto.read(
        Uint8List.fromList(const [0, 1, 2]),
        (_) async => fail('The unsupported file reached the decoder'),
      ),
      throwsA(_invalid(ReceiptPhotoProblem.unsupported)),
    );
  });

  test(
    'picker reads real PNG dimensions and rejects corrupt image headers',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final file = XFile.fromData(_png, name: 'receipt.png');
      final photo = await ReceiptPhotoPicker(_Picker(file))
          .pick(ImageSource.gallery);
      expect(photo?.contentType, 'image/png');
      expect(photo?.bytes, _png);
      final corrupted = XFile.fromData(_png.sublist(0, 8), name: 'corrupt.png');
      await expectLater(
        ReceiptPhotoPicker(_Picker(corrupted)).pick(ImageSource.gallery),
        throwsA(_invalid(ReceiptPhotoProblem.unreadable)),
      );
      expect(
        await ReceiptPhotoPicker(_Picker(null)).pick(ImageSource.gallery),
        isNull,
      );
    },
  );
}

HttpReceiptsRepository _repository(http.Client client) =>
    HttpReceiptsRepository(
      client,
      testBaseUri,
      tripId: 'trip-1',
      expenseId: 'expense-1',
    );

Matcher _invalid(ReceiptPhotoProblem problem) => isA<InvalidReceiptPhoto>()
    .having((error) => error.problem, 'problem', problem);

Future<Uint8List> _multipartPhoto(http.Request request) async {
  final type = MediaType.parse(request.headers['content-type']!);
  expect(type.mimeType, 'multipart/form-data');
  final parts = await MimeMultipartTransformer(type.parameters['boundary']!)
      .bind(Stream.value(request.bodyBytes))
      .toList();
  expect(parts, hasLength(1));
  final part = parts.single;
  expect(
    part.headers['content-disposition'],
    'form-data; name="file"; filename="receipt.png"',
  );
  expect(part.headers['content-type'], 'image/png');
  return http.ByteStream(part).toBytes();
}

class _Picker extends ImagePicker {
  _Picker(this.file);

  final XFile? file;

  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async => file;
}
