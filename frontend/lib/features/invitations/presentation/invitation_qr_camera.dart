import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../domain/invitation_qr.dart';

enum InvitationQrCameraError { permissionDenied, unavailable }

class InvitationQrCamera extends StatelessWidget {
  const InvitationQrCamera({
    super.key,
    required this.onCode,
    required this.onInvalidCode,
    required this.errorBuilder,
    this.controller,
    this.scanWindow,
  });

  final ValueChanged<String> onCode;
  final VoidCallback onInvalidCode;
  final Widget Function(BuildContext, InvitationQrCameraError) errorBuilder;
  final MobileScannerController? controller;
  final Rect? scanWindow;

  void _onDetect(BarcodeCapture capture) {
    var foundQr = false;
    for (final barcode in capture.barcodes) {
      if (barcode.format != BarcodeFormat.qrCode) continue;
      foundQr = true;
      final code = parseInvitationQr(barcode.rawValue);
      if (code != null) {
        onCode(code);
        return;
      }
    }
    if (foundQr) onInvalidCode();
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
    controller: controller,
    onDetect: _onDetect,
    errorBuilder: (context, error) => errorBuilder(
      context,
      error.errorCode == MobileScannerErrorCode.permissionDenied
          ? InvitationQrCameraError.permissionDenied
          : InvitationQrCameraError.unavailable,
    ),
    scanWindow: scanWindow,
  );
}
