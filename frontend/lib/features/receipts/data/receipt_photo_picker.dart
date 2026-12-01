import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';

import '../domain/expense_receipt.dart';
import '../domain/receipt_photo.dart';

class ReceiptPhotoPicker {
  ReceiptPhotoPicker(this._picker);

  final ImagePicker _picker;

  Future<ReceiptPhoto?> pick(ImageSource source) async {
    final file = await _picker.pickImage(source: source);
    if (file == null) return null;
    if (await file.length() > maxReceiptBytes) {
      throw const InvalidReceiptPhoto(ReceiptPhotoProblem.tooLarge);
    }
    return ReceiptPhoto.read(await file.readAsBytes(), _readDimensions);
  }

  static Future<({int width, int height})> _readDimensions(
    Uint8List bytes,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return (width: descriptor.width, height: descriptor.height);
      } finally {
        descriptor.dispose();
      }
    } on Exception {
      throw const InvalidReceiptPhoto(ReceiptPhotoProblem.unreadable);
    } finally {
      buffer.dispose();
    }
  }
}
