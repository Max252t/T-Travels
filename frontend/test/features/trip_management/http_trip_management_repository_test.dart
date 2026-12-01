import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:t_travels/features/trip_management/data/http_trip_management_repository.dart';
import 'package:t_travels/features/trip_management/domain/trip_cover_change.dart';
import 'package:t_travels/features/trip_management/domain/trip_edit_draft.dart';
import 'package:t_travels/features/trips/domain/trip.dart';

import '../../auth_test_support.dart';

const _tripId = 'c0af9845-e129-4047-8cb3-77ea14d3135f';
const _tripPath = '/api/v1/trips/$_tripId';
const _trip = {
  'id': _tripId,
  'name': 'Море',
  'destination': 'Сочи',
  'start_date': '2027-01-02',
  'end_date': '2027-01-09',
  'budget': 10000,
  'currency': 'RUB',
  'role': 'owner',
  'version': 3,
};

void main() {
  test('reads the signed budget amounts as integer kopecks', () async {
    final repository = _repository((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '$_tripPath/budget');
      return jsonResponse(200, {
        'budget': 10000,
        'spent': 10005,
        'remaining': -5,
        'currency': 'RUB',
      });
    });

    expect(await repository.loadBudget(), (
      budgetKopecks: 10000,
      spentKopecks: 10005,
      remainingKopecks: -5,
      currency: 'RUB',
    ));
  });

  test(
    'retries the same patch then asks for review of the fresh version',
    () async {
      var reads = 0;
      final patches = <Object?>[];
      final keys = <String?>[];
      final repository = _repository((request) async {
        expect(request.url.path, _tripPath);
        if (request.method == 'GET') {
          return ++reads == 1
              ? jsonResponse(200, _trip)
              : jsonResponse(200, {
                  ..._trip,
                  'version': 4,
                  'destination': 'Адлер',
                  'budget': 20000,
                });
        }
        expect(request.method, 'PATCH');
        patches.add(jsonDecode(request.body));
        keys.add(request.headers['Idempotency-Key']);
        return switch (patches.length) {
          1 => throw http.ClientException('connection dropped'),
          2 => errorResponse(409, 'VERSION_CONFLICT'),
          3 => jsonResponse(200, {
            ..._trip,
            'version': 5,
            'name': 'Лето',
            'destination': 'Адлер',
            'budget': 0,
          }),
          _ => fail('Unexpected mutation'),
        };
      });
      final draft = TripEditDraft(repository, await repository.loadTrip());
      draft.details = (
        name: 'Лето',
        destination: draft.details.destination,
        startDate: draft.details.startDate,
        endDate: draft.details.endDate,
        budgetKopecks: 0,
      );

      await expectLater(draft.save(), throwsA(isA<http.ClientException>()));
      expect(await draft.save(), TripEditResult.reviewConflict);
      expect(reads, 2);
      expect(patches, hasLength(2));
      expect(draft.current.version, 4);
      expect(draft.details.name, 'Лето');
      expect(draft.details.destination, 'Адлер');
      expect(draft.details.budgetKopecks, 0);

      expect(await draft.save(), TripEditResult.saved);
      expect(draft.current.version, 5);
      expect(await draft.save(), TripEditResult.unchanged);
      expect(patches, [
        {'version': 3, 'name': 'Лето', 'budget': 0},
        {'version': 3, 'name': 'Лето', 'budget': 0},
        {'version': 4, 'name': 'Лето', 'budget': 0},
      ]);
      expect(keys[0], matches(_uuid));
      expect(keys[1], keys[0]);
      expect(keys[2], matches(_uuid));
      expect(keys[2], isNot(keys[0]));
    },
  );

  test('sends only changed destination and dates in ISO date format', () async {
    final repository = _repository((request) async {
      if (request.method == 'GET') return jsonResponse(200, _trip);
      expect(request.method, 'PATCH');
      expect(jsonDecode(request.body), {
        'version': 3,
        'destination': 'Адлер',
        'start_date': '2027-02-01',
        'end_date': '2027-02-10',
      });
      return jsonResponse(200, {
        ..._trip,
        'version': 4,
        'destination': 'Адлер',
        'start_date': '2027-02-01',
        'end_date': '2027-02-10',
      });
    });
    final draft = TripEditDraft(repository, await repository.loadTrip());
    draft.details = (
      name: draft.details.name,
      destination: 'Адлер',
      startDate: DateTime(2027, 2, 1),
      endDate: DateTime(2027, 2, 10),
      budgetKopecks: draft.details.budgetKopecks,
    );
    expect(await draft.save(), TripEditResult.saved);
  });

  test(
    'does not replace a failed conflict refresh with another write',
    () async {
      var patches = 0;
      var reads = 0;
      final repository = _repository((request) async {
        if (request.method == 'PATCH') {
          patches++;
          return errorResponse(409, 'VERSION_CONFLICT');
        }
        return switch (++reads) {
          1 => jsonResponse(200, _trip),
          2 => errorResponse(500, 'INTERNAL_ERROR'),
          _ => jsonResponse(200, {..._trip, 'version': 4}),
        };
      });
      final draft = TripEditDraft(repository, await repository.loadTrip());
      draft.details = (
        name: 'Лето',
        destination: draft.details.destination,
        startDate: draft.details.startDate,
        endDate: draft.details.endDate,
        budgetKopecks: draft.details.budgetKopecks,
      );

      await expectLater(draft.save(), throwsA(isA<http.ClientException>()));
      expect(draft.details.name, 'Лето');
      expect(await draft.save(), TripEditResult.reviewConflict);
      expect(patches, 1);
      expect(draft.current.version, 4);
      expect(draft.details.name, 'Лето');
    },
  );

  test(
    'replays the cover write with the same key and rereads the trip',
    () async {
      final putKeys = <String?>[];
      final deleteKeys = <String?>[];
      var hasCover = false;
      var failNextRead = true;
      final repository = _repository((request) async {
        switch (request.method) {
          case 'PUT':
            expect(request.url.path, '$_tripPath/image');
            expect(
              request.headers['content-type'],
              startsWith('multipart/form-data;'),
            );
            expect(request.body, contains('name="file"; filename="cover.png"'));
            expect(request.body, contains('trip photo'));
            putKeys.add(request.headers['Idempotency-Key']);
            hasCover = true;
            if (putKeys.length == 1) {
              throw http.ClientException('connection dropped after upload');
            }
            return noContent();
          case 'DELETE':
            expect(request.url.path, '$_tripPath/image');
            deleteKeys.add(request.headers['Idempotency-Key']);
            hasCover = false;
            if (deleteKeys.length == 1) {
              throw http.ClientException('connection dropped after delete');
            }
            return noContent();
          case 'GET':
            expect(request.url.path, _tripPath);
            if (failNextRead) {
              failNextRead = false;
              return errorResponse(500, 'INTERNAL_ERROR');
            }
            return jsonResponse(200, {
              ..._trip,
              if (hasCover) 'image_url': '$_tripPath/image',
            });
          default:
            fail('Unexpected request');
        }
      });
      final bytes = Uint8List.fromList(utf8.encode('trip photo'));
      final replacement = TripCoverChange.replace(
        TripCover(
          bytes: bytes,
          filename: 'cover.png',
          contentType: 'image/png',
        ),
      );
      bytes.fillRange(0, bytes.length, 0);

      await expectLater(
        replacement.save(repository),
        throwsA(isA<http.ClientException>()),
      );
      await expectLater(
        replacement.save(repository),
        throwsA(isA<http.ClientException>()),
      );
      expect((await replacement.save(repository)).trip.hasCover, isTrue);
      expect(putKeys, [matches(_uuid), putKeys.first]);

      final deletion = TripCoverChange.delete();
      await expectLater(
        deletion.save(repository),
        throwsA(isA<http.ClientException>()),
      );
      expect((await deletion.save(repository)).trip.hasCover, isFalse);
      expect(deleteKeys, [matches(_uuid), deleteKeys.first]);
      expect(deleteKeys.first, isNot(putKeys.first));
    },
  );

  test('replays the exact multipart request after renewing auth', () async {
    final uploads = <http.Request>[];
    final session = testSession((request) async {
      switch (request.url.path) {
        case '/api/v1/users/me':
          return jsonResponse(200, testUser);
        case '/api/v1/auth/refresh':
          return tokenResponse(rotatedTokens);
        case '$_tripPath/image':
          uploads.add(request);
          return uploads.length == 1
              ? errorResponse(401, 'UNAUTHORIZED')
              : noContent();
        case _tripPath:
          return jsonResponse(200, {..._trip, 'image_url': '$_tripPath/image'});
        default:
          fail('Unexpected request');
      }
    }, store: MemoryTokenStore(initialTokens));
    addTearDown(session.dispose);
    await session.restore();
    final repository = HttpTripManagementRepository(
      session.client,
      session.baseUri,
      _tripId,
    );
    final replacement = TripCoverChange.replace(
      TripCover(
        bytes: Uint8List.fromList([0, 1, 255]),
        filename: 'cover.png',
        contentType: 'image/png',
      ),
    );

    expect((await replacement.save(repository)).trip.hasCover, isTrue);
    expect(uploads, hasLength(2));
    expect(
      uploads[0].headers['authorization'],
      'Bearer ${initialTokens.accessToken}',
    );
    expect(
      uploads[1].headers['authorization'],
      'Bearer ${rotatedTokens.accessToken}',
    );
    expect(
      uploads[1].headers['Idempotency-Key'],
      uploads[0].headers['Idempotency-Key'],
    );
    expect(
      uploads[1].headers['content-type'],
      uploads[0].headers['content-type'],
    );
    expect(uploads[1].bodyBytes, uploads[0].bodyBytes);
  });
}

final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

HttpTripManagementRepository _repository(MockClientHandler handler) =>
    HttpTripManagementRepository(MockClient(handler), testBaseUri, _tripId);
