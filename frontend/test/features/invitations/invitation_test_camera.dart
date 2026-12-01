import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class InvitationTestCamera extends MobileScannerPlatform {
  InvitationTestCamera({this.error}) {
    final original = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = this;
    addTearDown(() async {
      MobileScannerPlatform.instance = original;
      await _captures.close();
    });
  }

  final MobileScannerErrorCode? error;
  final _captures = StreamController<BarcodeCapture>.broadcast();

  void detect(List<Barcode> barcodes) {
    _captures.add(BarcodeCapture(barcodes: barcodes));
  }

  @override
  Stream<BarcodeCapture?> get barcodesStream => _captures.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    if (error case final code?) throw MobileScannerException(errorCode: code);
    return const MobileScannerViewAttributes(
      cameraDirection: CameraFacing.back,
      currentTorchMode: TorchState.off,
      size: Size(480, 640),
    );
  }

  @override
  Widget buildCameraView() => const SizedBox.expand();

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}
