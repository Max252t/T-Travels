import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:t_travels/features/invitations/domain/invitation_qr.dart';
import 'package:t_travels/features/invitations/domain/trip_invitation.dart';
import 'package:t_travels/features/invitations/presentation/invitation_qr_camera.dart';
import 'package:t_travels/features/invitations/presentation/invitation_qr_code.dart';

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
      final codes = <String>[];
      var invalid = 0;
      final camera = InvitationQrCamera(
        onCode: codes.add,
        onInvalidCode: () => invalid++,
        errorBuilder: (_, _) => const SizedBox.shrink(),
      );
      await tester.pumpWidget(const MaterialApp(home: Placeholder()));
      // Read the callbacks without mounting the native camera.
      final context = tester.element(find.byType(Placeholder));
      final scanner = camera.build(context) as MobileScanner;
      scanner.onDetect!(
        const BarcodeCapture(
          barcodes: [Barcode(format: BarcodeFormat.code128, rawValue: _code)],
        ),
      );
      expect(invalid, 0);
      expect(codes, isEmpty);
      scanner.onDetect!(
        const BarcodeCapture(
          barcodes: [
            Barcode(format: BarcodeFormat.qrCode, rawValue: 'INVALID'),
          ],
        ),
      );
      expect(invalid, 1);
      expect(codes, isEmpty);
      scanner.onDetect!(
        const BarcodeCapture(
          barcodes: [
            Barcode(format: BarcodeFormat.qrCode, rawValue: 'INVALID'),
            Barcode(format: BarcodeFormat.qrCode, rawValue: _code),
          ],
        ),
      );
      expect(invalid, 1);
      expect(codes, [_code]);
    },
  );

  testWidgets('distinguishes camera permission denial from camera errors', (
    tester,
  ) async {
    InvitationQrCameraError? reported;
    final camera = InvitationQrCamera(
      onCode: (_) => fail('Camera errors must not return a code'),
      onInvalidCode: () =>
          fail('Camera errors must not be reported as QR codes'),
      errorBuilder: (_, error) {
        reported = error;
        return const SizedBox.shrink();
      },
    );
    await tester.pumpWidget(const MaterialApp(home: Placeholder()));
    final context = tester.element(find.byType(Placeholder));
    final scanner = camera.build(context) as MobileScanner;
    scanner.errorBuilder!(
      context,
      const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      ),
    );
    expect(reported, InvitationQrCameraError.permissionDenied);
    scanner.errorBuilder!(
      context,
      const MobileScannerException(
        errorCode: MobileScannerErrorCode.genericError,
      ),
    );
    expect(reported, InvitationQrCameraError.unavailable);
  });
}
