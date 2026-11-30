import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:t_travels/app/app_theme.dart';
import 'package:t_travels/features/trips/data/http_trips_repository.dart';
import 'package:t_travels/features/trips/domain/trip.dart';
import 'package:t_travels/features/trips/presentation/trips_screen.dart';

const _tripsPath = '/api/v1/trips';
const _tripId = '68bed285-c329-4da0-b4a9-6c5990018ac9';
const _name = 'Летние каникулы';
const _destination = 'Томск';
final _uuid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');

void main() {
  test('budget conversion is exact and enforces the API limits', () {
    expect(parseTripBudget(' 12\u202f345,67 '), 1234567);
    expect(parseTripBudget('0.1'), 10);
    expect(parseTripBudget('0'), 0);
    expect(parseTripBudget('10000000000.00'), maxTripBudgetKopecks);
    for (final invalid in ['10000000000.01', '1.002', '-1', '1e2', '12,']) {
      expect(parseTripBudget(invalid), isNull, reason: invalid);
    }
  });

  testWidgets(
    'shows loading, retries a failed request and shows an empty list',
    (tester) async {
      final firstPage = Completer<http.Response>();
      var requests = 0;
      await _pumpTrips(
        tester,
        MockClient((request) async {
          expect(request.method, 'GET');
          expect(request.url.path, _tripsPath);
          expect(request.url.queryParameters, {'limit': '20', 'offset': '0'});
          requests++;
          return requests == 1 ? firstPage.future : _json([]);
        }),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      firstPage.complete(http.Response('', 503));
      await tester.pumpAndSettle();
      expect(find.text('Не удалось загрузить поездки'), findsOneWidget);

      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(requests, 2);
      expect(find.text('Пока нет поездок'), findsOneWidget);
      expect(find.text('Создать поездку'), findsOneWidget);
    },
  );

  testWidgets('creates a trip, refreshes the list and opens its live details', (
    tester,
  ) async {
    Map<String, dynamic>? created;
    var listReads = 0;
    var detailReads = 0;
    await _pumpTrips(
      tester,
      MockClient((request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _tripsPath):
            listReads++;
            return _json([?created]);
          case ('POST', _tripsPath):
            expect(request.headers['idempotency-key'], matches(_uuid));
            expect(jsonDecode(utf8.decode(request.bodyBytes)), {
              'name': _name,
              'destination': _destination,
              'start_date': '2027-01-17',
              'end_date': '2027-01-19',
              'budget': 1234567,
            });
            created = _trip();
            return _json(created, 201);
          case ('GET', '$_tripsPath/$_tripId'):
            detailReads++;
            return _json({...created!, 'destination': 'Томская область'});
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      }),
    );

    await _fillTrip(tester);
    await tester.tap(find.text('Создать поездку'));
    await tester.pumpAndSettle();
    expect(listReads, 2);
    expect(find.text(_name), findsOneWidget);

    await tester.tap(find.text(_name));
    await tester.pumpAndSettle();
    expect(detailReads, 1);
    expect(find.text('О поездке'), findsOneWidget);
    expect(find.text('Томская область'), findsOneWidget);
    expect(find.text('12\u00a0345,67\u00a0₽'), findsOneWidget);
  });

  testWidgets(
    'retries an ambiguous create with the same key and no duplicate',
    (tester) async {
      final tripsByKey = <String, Map<String, dynamic>>{};
      final keys = <String>[];
      await _pumpTrips(
        tester,
        MockClient((request) async {
          expect(request.url.path, _tripsPath);
          if (request.method == 'GET') return _json(tripsByKey.values.toList());

          expect(request.method, 'POST');
          final key = request.headers['idempotency-key']!;
          keys.add(key);
          final trip = tripsByKey.putIfAbsent(key, _trip);
          if (keys.length == 1) throw http.ClientException('response lost');
          return _json(trip, 201);
        }),
      );

      await _fillTrip(tester);
      await tester.tap(find.text('Создать поездку'));
      await tester.pumpAndSettle();
      expect(find.text('Повторить создание'), findsOneWidget);

      await tester.tap(find.text('Повторить создание'));
      await tester.pumpAndSettle();
      expect(keys, [keys.first, keys.first]);
      expect(tripsByKey, hasLength(1));
      expect(find.text(_name), findsOneWidget);
    },
  );

  testWidgets(
    'resumes a lost create after Back and gives a fresh create a new key',
    (tester) async {
      final tripsByKey = <String, Map<String, dynamic>>{};
      final keys = <String>[];
      final bodies = <String>[];
      var listReads = 0;
      await _pumpTrips(
        tester,
        MockClient((request) async {
          expect(request.url.path, _tripsPath);
          if (request.method == 'GET') {
            listReads++;
            return _json(tripsByKey.values.toList());
          }

          expect(request.method, 'POST');
          final key = request.headers['idempotency-key']!;
          keys.add(key);
          bodies.add(utf8.decode(request.bodyBytes));
          final trip = tripsByKey.putIfAbsent(
            key,
            () => {..._trip(), 'id': 'test-trip-${tripsByKey.length}'},
          );
          if (keys.length == 1) throw http.ClientException('response lost');
          return _json(trip, 201);
        }),
      );

      await _fillTrip(tester);
      await tester.tap(find.text('Создать поездку'));
      await tester.pumpAndSettle();
      expect(find.text('Повторить создание'), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(listReads, 2);
      expect(find.text(_name), findsOneWidget);

      await tester.tap(find.text('Продолжить создание'));
      await tester.pumpAndSettle();
      expect(find.text(_name), findsOneWidget);
      expect(find.text(_destination), findsOneWidget);
      await tester.tap(find.text('Повторить создание'));
      await tester.pumpAndSettle();
      expect(keys, [keys.first, keys.first]);
      expect(bodies, [bodies.first, bodies.first]);
      expect(tripsByKey, hasLength(1));
      expect(find.text('Продолжить создание'), findsNothing);
      expect(find.text(_name), findsOneWidget);

      await _fillTrip(tester);
      await tester.tap(find.text('Создать поездку'));
      await tester.pumpAndSettle();
      expect(keys, hasLength(3));
      expect(keys.last, isNot(keys.first));
      expect(bodies.last, bodies.first);
      expect(tripsByKey, hasLength(2));
      expect(find.text(_name), findsNWidgets(2));
    },
  );

  testWidgets(
    'retries only the failed cover and loads it through the injected client',
    (tester) async {
      var created = false;
      var posts = 0;
      var coverReads = 0;
      final uploadKeys = <String>[];
      final picker = _TestImagePicker();
      final client = _TestAuthenticatedClient(
        MockClient((request) async {
          expect(request.headers['authorization'], 'Bearer test-session');
          switch ((request.method, request.url.path)) {
            case ('GET', _tripsPath):
              return _json([
                if (created) _trip(hasCover: uploadKeys.length > 1),
              ]);
            case ('POST', _tripsPath):
              created = true;
              posts++;
              return _json(_trip(), 201);
            case ('PUT', '$_tripsPath/$_tripId/image'):
              expect(created, isTrue);
              final key = request.headers['idempotency-key']!;
              expect(key, matches(_uuid));
              uploadKeys.add(key);
              expect(
                request.headers['content-type'],
                startsWith('multipart/form-data; boundary='),
              );
              final body = latin1.decode(request.bodyBytes);
              expect(body, contains('name="file"; filename="cover.png"'));
              expect(body, contains('content-type: image/png'));
              return http.Response('', uploadKeys.length == 1 ? 500 : 204);
            case ('GET', '$_tripsPath/$_tripId/image'):
              coverReads++;
              return MockClient.pngResponse();
            default:
              fail('Unexpected request: ${request.method} ${request.url}');
          }
        }),
      );
      await _pumpTrips(tester, client, imagePicker: picker);

      await _fillTrip(tester, cover: true);
      await tester.tap(find.text('Создать поездку'));
      await tester.pumpAndSettle();
      expect(find.text('Поездка создана'), findsOneWidget);
      expect(find.text('К списку поездок'), findsOneWidget);
      expect(
        find.text('Не удалось загрузить обложку. Поездка уже в списке.'),
        findsOneWidget,
      );

      await tester.tap(find.text('Повторить загрузку фото'));
      await tester.pumpAndSettle();
      expect(posts, 1);
      expect(uploadKeys, [uploadKeys.first, uploadKeys.first]);
      expect(find.text(_name), findsOneWidget);
      expect(coverReads, 1);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Image && widget.image is MemoryImage,
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a trip stays available when the user leaves after a failed upload',
    (tester) async {
      var created = false;
      var uploads = 0;
      await _pumpTrips(
        tester,
        MockClient((request) async {
          switch ((request.method, request.url.path)) {
            case ('GET', _tripsPath):
              return _json([if (created) _trip()]);
            case ('POST', _tripsPath):
              created = true;
              return _json(_trip(), 201);
            case ('PUT', '$_tripsPath/$_tripId/image'):
              uploads++;
              return http.Response('', 500);
            case ('GET', '$_tripsPath/$_tripId'):
              return _json(_trip());
            default:
              fail('Unexpected request: ${request.method} ${request.url}');
          }
        }),
        imagePicker: _TestImagePicker(),
      );

      await _fillTrip(tester, cover: true);
      await tester.tap(find.text('Создать поездку'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('К списку поездок'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(_name));
      await tester.pumpAndSettle();
      expect(uploads, 1);
      expect(find.text(_destination), findsOneWidget);
    },
  );

  testWidgets('loads another page at the expected offset and retries it', (
    tester,
  ) async {
    final offsets = <String?>[];
    await _pumpTrips(
      tester,
      MockClient((request) async {
        final offset = request.url.queryParameters['offset'];
        offsets.add(offset);
        if (offset == '0') {
          return _json(
            List.generate(
              20,
              (index) => {
                ..._trip(),
                'id': 'test-trip-$index',
                'name': 'Поездка $index',
              },
            ),
          );
        }
        if (offsets.length == 2) return http.Response('', 503);
        return _json([_trip()]);
      }),
    );
    await tester.pumpAndSettle();
    expect(find.text('Поездка 0'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Загрузить ещё'), 400);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Загрузить ещё'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Повторить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(offsets, ['0', '20', '20']);
    await tester.ensureVisible(find.text(_name));
    expect(find.text(_name), findsOneWidget);
    expect(find.text('Загрузить ещё'), findsNothing);
  });

  testWidgets('refresh retries a failed cover request and shows the photo', (
    tester,
  ) async {
    var listReads = 0;
    var coverReads = 0;
    await _pumpTrips(
      tester,
      MockClient((request) async {
        switch ((request.method, request.url.path)) {
          case ('GET', _tripsPath):
            listReads++;
            return _json([_trip(hasCover: true)]);
          case ('GET', '$_tripsPath/$_tripId/image'):
            if (++coverReads == 1) throw http.ClientException('offline');
            return MockClient.pngResponse();
          default:
            fail('Unexpected request: ${request.method} ${request.url}');
        }
      }),
    );
    final coverImage = find.byWidgetPredicate(
      (widget) => widget is Image && widget.image is MemoryImage,
    );
    await tester.pumpAndSettle();
    expect(coverReads, 1);
    expect(coverImage, findsNothing);
    expect(find.text(_name), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(listReads, 2);
    expect(coverReads, 2);
    expect(coverImage, findsOneWidget);
    await tester.runAsync(() async {
      final image = tester.widget<Image>(coverImage);
      await precacheImage(image.image, tester.element(coverImage));
    });
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: coverImage,
        matching: find.byWidgetPredicate(
          (widget) => widget is RawImage && widget.image != null,
        ),
      ),
      findsOneWidget,
    );
  });
}

Future<void> _pumpTrips(
  WidgetTester tester,
  http.Client client, {
  ImagePicker? imagePicker,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(client.close);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('ru')],
      home: TripsScreen(
        repository: HttpTripsRepository(
          client,
          Uri.parse('https://trips.test/'),
        ),
        imagePicker: imagePicker,
      ),
    ),
  );
}

Future<void> _fillTrip(WidgetTester tester, {bool cover = false}) async {
  await tester.pumpAndSettle();
  await tester.tap(find.text('Создать поездку'));
  await tester.pumpAndSettle();
  await tester.enterText(find.widgetWithText(TextFormField, 'Название'), _name);
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Куда'),
    _destination,
  );
  await tester.enterText(
    find.widgetWithText(TextFormField, 'Общий бюджет'),
    '12 345,67',
  );
  await _pickDate(tester, 'Дата начала', DateTime(2027, 1, 17));
  await _pickDate(tester, 'Дата окончания', DateTime(2027, 1, 19));
  if (cover) {
    await tester.tap(find.text('Добавить фото'));
    await tester.pumpAndSettle();
    expect(find.text('cover.png'), findsOneWidget);
    await tester.tap(find.text('Использовать фото'));
    await tester.pumpAndSettle();
  }
}

Future<void> _pickDate(WidgetTester tester, String label, DateTime date) async {
  final field = find.text(label);
  final strings = MaterialLocalizations.of(tester.element(field));
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip(strings.inputDateModeButtonLabel));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.descendant(
      of: find.byType(DatePickerDialog),
      matching: find.byType(TextFormField),
    ),
    strings.formatCompactDate(date),
  );
  await tester.tap(find.text(strings.okButtonLabel));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _trip({bool hasCover = false}) => {
  'id': _tripId,
  'name': _name,
  'destination': _destination,
  'start_date': '2027-01-17',
  'end_date': '2027-01-19',
  'budget': 1234567,
  'currency': 'RUB',
  'version': 1,
  'role': 'owner',
  if (hasCover) 'image_url': '$_tripsPath/$_tripId/image',
};

http.Response _json(Object? body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

class _TestImagePicker extends ImagePicker {
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async =>
      XFile.fromData(MockClient.pngResponse().bodyBytes, path: 'cover.png');
}

class _TestAuthenticatedClient extends http.BaseClient {
  _TestAuthenticatedClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['Authorization'] = 'Bearer test-session';
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
