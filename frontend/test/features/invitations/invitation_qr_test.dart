import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:t_travels/features/invitations/domain/invitation_qr.dart';
import 'package:t_travels/features/invitations/domain/trip_invitation.dart';
import 'package:t_travels/features/invitations/presentation/invitation_qr_camera.dart';
import 'package:t_travels/features/invitations/presentation/invitation_qr_code.dart';

import 'invitation_test_camera.dart';

const _code = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';

void main() {
  test('accepts only the original API code as the QR payload', () {
    expect(parseInvitationQr(_code), _code);
    expect(parseInvitationQr('BCDEFGHIJKLMNOPQRSTUVWXYZ7'), isNotNull);
    for (final payload in [
      null,
      '',
      _code.toLowerCase(),
      ' $_code',
      '$_code\n',
      '${_code.substring(1)}0',
      'https://example.com/$_code',
    ]) {
      expect(parseInvitationQr(payload), isNull, reason: '$payload');
    }
  });

  testWidgets('paints a QR for a valid invitation response', (tester) async {
    final invitation = TripInvitation.fromJson({
      'id': 'e2155c4b-5201-4640-ad66-86902bc8bdab',
      'code': _code,
      'expires_at': '2027-01-19T15:00:00Z',
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Center(child: InvitationQrCode(code: invitation.code, size: 200)),
      ),
    );
    final qr = find.byType(QrImageView);
    expect(tester.getSize(qr), const Size.square(200));
    expect(
      find.descendant(
        of: qr,
        matching: find.byWidgetPredicate(
          (widget) => widget is CustomPaint && widget.painter is QrPainter,
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'reports invalid QR, ignores other formats and forwards valid QR',
    (tester) async {
      final camera = InvitationTestCamera();
      final codes = <String>[];
      var invalid = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: InvitationQrCamera(
            onCode: codes.add,
            onInvalidCode: () => invalid++,
            errorBuilder: (_, error) => fail('Unexpected camera error: $error'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      camera.detect(const [
        Barcode(format: BarcodeFormat.code128, rawValue: _code),
      ]);
      await tester.pump();
      expect(invalid, 0);
      expect(codes, isEmpty);
      camera.detect(const [
        Barcode(format: BarcodeFormat.qrCode, rawValue: 'INVALID'),
      ]);
      await tester.pump();
      expect(invalid, 1);
      expect(codes, isEmpty);
      camera.detect(const [
        Barcode(format: BarcodeFormat.qrCode, rawValue: 'INVALID'),
        Barcode(format: BarcodeFormat.qrCode, rawValue: _code),
      ]);
      await tester.pump();
      expect(invalid, 1);
      expect(codes, [_code]);
    },
  );

  const cameraErrors = {
    MobileScannerErrorCode.permissionDenied:
        InvitationQrCameraError.permissionDenied,
    MobileScannerErrorCode.genericError: InvitationQrCameraError.unavailable,
  };
  for (final entry in cameraErrors.entries) {
    testWidgets('forwards camera error ${entry.key.name}', (tester) async {
      InvitationTestCamera(error: entry.key);
      await tester.pumpWidget(
        MaterialApp(
          home: InvitationQrCamera(
            onCode: (_) => fail('Camera errors must not return a code'),
            onInvalidCode: () =>
                fail('Camera errors must not be reported as QR codes'),
            errorBuilder: (_, error) => Text(error.name),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value.name), findsOneWidget);
    });
  }
}
