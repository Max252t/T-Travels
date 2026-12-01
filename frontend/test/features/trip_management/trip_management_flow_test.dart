import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
// The platform fake keeps the real app and picker entry points in this test.
// ignore: depend_on_referenced_packages
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:t_travels/app/travel_app.dart';

import '../../auth_test_support.dart';

const _tripId = 'c0af9845-e129-4047-8cb3-77ea14d3135f';
const _tripPath = '/api/v1/trips/$_tripId';
const _imagePath = '$_tripPath/image';
const _tripName = 'Выходные в Казани';
final _oldCover = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGP4z8DwHwAFAAH/iZk9HQAAAABJRU5ErkJggg==',
);
final _newCover = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGNgYPj/HwADAgH/5ncLrgAAAABJRU5ErkJggg==',
);

void main() {
  testWidgets('a member opens budget analytics and sees a negative balance', (
    tester,
  ) async {
    var budgetReads = 0;
    await _pumpApp(
      tester,
      trip: () => _trip(owner: false, hasCover: false),
      handle: (request) {
        expect(request.method, 'GET');
        expect(request.url.path, '$_tripPath/budget');
        budgetReads++;
        return _budget();
      },
    );

    await tester.tap(find.text(_tripName));
    await tester.pumpAndSettle();
    expect(find.text('Добавить фото'), findsNothing);
    expect(find.text('Удалить фото'), findsNothing);
    expect(find.textContaining('Осталось −0,05'), findsOneWidget);
    await tester.tap(find.text('Потрачено из бюджета'));
    await tester.pumpAndSettle();

    expect(find.text('Аналитика бюджета'), findsOneWidget);
    expect(find.text('100,05\u00a0₽'), findsOneWidget);
    expect(
      find.text('Лимит 100\u00a0₽ · Осталось −0,05\u00a0₽'),
      findsOneWidget,
    );
    expect(budgetReads, 2);
  });

  testWidgets('replacement and removal refresh the cover in details and home', (
    tester,
  ) async {
    final previousPicker = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _GalleryPicker();
    addTearDown(() => ImagePickerPlatform.instance = previousPicker);

    Uint8List? cover = _oldCover;
    var uploads = 0;
    var deletions = 0;
    var imageReads = 0;
    await _pumpApp(
      tester,
      trip: () => _trip(owner: true, hasCover: cover != null),
      handle: (request) {
        switch ((request.method, request.url.path)) {
          case ('GET', '$_tripPath/budget'):
            return _budget();
          case ('GET', _imagePath):
            imageReads++;
            return http.Response.bytes(cover!, 200);
          case ('PUT', _imagePath):
            expect(request.headers['Idempotency-Key'], isNotEmpty);
            expect(
              latin1.decode(request.bodyBytes),
              contains('name="file"; filename="new-cover.png"'),
            );
            uploads++;
            cover = _newCover;
            return noContent();
          case ('DELETE', _imagePath):
            expect(request.headers['Idempotency-Key'], isNotEmpty);
            deletions++;
            cover = null;
            return noContent();
          default:
            fail('Unexpected request ${request.method} ${request.url.path}');
        }
      },
    );

    expect(_image(_oldCover), findsOneWidget);
    await tester.tap(find.text(_tripName));
    await tester.pumpAndSettle();
    expect(_image(_oldCover), findsOneWidget);

    await tester.tap(find.text('Заменить фото'));
    await tester.pumpAndSettle();
    expect(find.text('new-cover.png'), findsOneWidget);
    expect(uploads, 0);
    await tester.tap(find.text('Использовать фото'));
    await tester.pumpAndSettle();
    expect(uploads, 1);
    expect(find.text('Обложка поездки'), findsNothing);
    expect(_image(_newCover), findsOneWidget);
    expect(_image(_oldCover), findsNothing);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('О поездке'), findsNothing);
    expect(imageReads, 4);
    expect(_image(_newCover), findsOneWidget);
    expect(_image(_oldCover), findsNothing);
    expect(uploads, 1);

    await tester.tap(find.text(_tripName));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить фото'));
    await tester.pumpAndSettle();
    expect(deletions, 0);
    await tester.tap(find.text('Удалить фото'));
    await tester.pumpAndSettle();
    expect(find.text('Добавить фото'), findsOneWidget);
    expect(_image(_newCover), findsNothing);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text(_tripName), findsOneWidget);
    expect(_image(_newCover), findsNothing);
    expect(deletions, 1);
  });
}

Finder _image(Uint8List bytes) => find.byWidgetPredicate(
  (widget) =>
      widget is Image &&
      widget.image is MemoryImage &&
      listEquals((widget.image as MemoryImage).bytes, bytes),
);

Map<String, Object> _trip({required bool owner, required bool hasCover}) => {
  'id': _tripId,
  'name': _tripName,
  'destination': 'Казань',
  'start_date': '2027-01-02',
  'end_date': '2027-01-09',
  'budget': 10000,
  'currency': 'RUB',
  'role': owner ? 'owner' : 'member',
  'version': 3,
  if (hasCover) 'image_url': _imagePath,
};

http.Response _budget() => jsonResponse(200, {
  'budget': 10000,
  'spent': 10005,
  'remaining': -5,
  'currency': 'RUB',
});

Future<void> _pumpApp(
  WidgetTester tester, {
  required Map<String, Object> Function() trip,
  required http.Response Function(http.Request) handle,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  final session = testSession((request) async {
    expect(
      request.headers['authorization'],
      'Bearer ${initialTokens.accessToken}',
    );
    return switch (request.url.path) {
      '/api/v1/users/me' => jsonResponse(200, testUser),
      '/api/v1/notifications' => jsonResponse(200, []),
      '/api/v1/trips' => jsonResponse(200, [trip()]),
      _tripPath => jsonResponse(200, trip()),
      _ => handle(request),
    };
  }, store: MemoryTokenStore(initialTokens));
  addTearDown(session.dispose);
  await session.restore();
  await tester.pumpWidget(TravelApp(session: session));
  await tester.pumpAndSettle();
}

class _GalleryPicker extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    expect(source, ImageSource.gallery);
    return XFile.fromData(_newCover, path: 'new-cover.png');
  }
}
