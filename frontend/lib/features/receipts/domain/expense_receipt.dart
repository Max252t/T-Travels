const maxReceiptBytes = 5 * 1024 * 1024;
const maxReceiptSide = 4096;
const maxReceiptPixels = 12000000;

typedef ExpenseReceipt = ({
  String contentType,
  int sizeBytes,
  DateTime updatedAt,
});
