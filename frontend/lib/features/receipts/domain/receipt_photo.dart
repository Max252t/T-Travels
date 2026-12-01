import 'dart:typed_data';

import 'package:mime/mime.dart';

import 'expense_receipt.dart';

enum ReceiptPhotoProblem { tooLarge, unsupported, dimensions, unreadable }

class InvalidReceiptPhoto implements Exception {
  const InvalidReceiptPhoto(this.problem);

  final ReceiptPhotoProblem problem;
}

class ReceiptPhoto {
  const ReceiptPhoto._(this.bytes, this.contentType);

  final Uint8List bytes;
  final String contentType;

  String get filename =>
      contentType == 'image/png' ? 'receipt.png' : 'receipt.jpg';

  static Future<ReceiptPhoto> read(
    Uint8List bytes,
    Future<({int width, int height})> Function(Uint8List) readDimensions,
  ) async {
    if (bytes.length > maxReceiptBytes) {
      throw const InvalidReceiptPhoto(ReceiptPhotoProblem.tooLarge);
    }

    final contentType = lookupMimeType('', headerBytes: bytes);
    if (contentType != 'image/jpeg' && contentType != 'image/png') {
      throw const InvalidReceiptPhoto(ReceiptPhotoProblem.unsupported);
    }

    final snapshot = Uint8List.fromList(bytes).asUnmodifiableView();
    final (:width, :height) = await readDimensions(snapshot);
    if (width > maxReceiptSide ||
        height > maxReceiptSide ||
        width * height > maxReceiptPixels) {
      throw const InvalidReceiptPhoto(ReceiptPhotoProblem.dimensions);
    }
    return ReceiptPhoto._(snapshot, contentType!);
  }
}
