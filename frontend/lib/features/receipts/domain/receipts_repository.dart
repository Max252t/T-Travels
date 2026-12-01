import 'dart:typed_data';

import 'expense_receipt.dart';
import 'receipt_photo.dart';

abstract interface class ReceiptsRepository {
  Future<Uint8List> download();

  Future<ExpenseReceipt> upload(
    ReceiptPhoto photo, {
    required String idempotencyKey,
  });

  Future<void> delete({required String idempotencyKey});
}
