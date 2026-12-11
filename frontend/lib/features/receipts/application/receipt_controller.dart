import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../domain/expense_receipt.dart';
import '../domain/receipt_photo.dart';
import '../domain/receipts_repository.dart';

enum ReceiptAction { download, upload, delete }

class ReceiptController extends ChangeNotifier {
  ReceiptController(
    this._repository, {
    required ExpenseReceipt? initialReceipt,
    required this.canEdit,
  }) : _receipt = initialReceipt;

  final ReceiptsRepository _repository;
  final bool canEdit;
  final _uuid = const Uuid();

  ExpenseReceipt? _receipt;
  ExpenseReceipt? get receipt => _receipt;

  ReceiptAction? _action;
  ReceiptAction? get action => _action;

  ({ReceiptPhoto photo, String key})? _upload;
  ReceiptPhoto? get selectedPhoto => _upload?.photo;
  String? _deleteKey;

  bool _disposed = false;

  void selectPhoto(ReceiptPhoto photo) {
    _checkCanEdit();
    final selected = _upload;
    if (selected != null && listEquals(selected.photo.bytes, photo.bytes)) {
      return;
    }
    _upload = (photo: photo, key: _uuid.v4());
    notifyListeners();
  }

  void clearSelection() {
    _checkCanEdit();
    _upload = null;
    notifyListeners();
  }

  Future<Uint8List> download() =>
      _run(ReceiptAction.download, _repository.download);

  Future<void> upload() async {
    _checkCanEdit();
    final pending = _upload;
    if (pending == null) throw StateError('Select a receipt photo first');

    await _run(ReceiptAction.upload, () async {
      _receipt = await _repository.upload(
        pending.photo,
        idempotencyKey: pending.key,
      );
      _upload = null;
      _deleteKey = null;
    });
  }

  Future<void> delete() async {
    _checkCanEdit();
    if (_receipt == null) throw StateError('No receipt to delete');
    final key = _deleteKey ??= _uuid.v4();

    await _run(ReceiptAction.delete, () async {
      await _repository.delete(idempotencyKey: key);
      _receipt = null;
      _upload = null;
      _deleteKey = null;
    });
  }

  void _checkCanEdit() {
    _checkIdle();
    if (!canEdit) throw StateError('Editing this receipt is forbidden');
  }

  void _checkIdle() {
    if (_disposed) throw StateError('Receipt controller is disposed');
    if (_action != null) throw StateError('A receipt operation is in progress');
  }

  Future<T> _run<T>(ReceiptAction action, Future<T> Function() task) async {
    _checkIdle();
    _action = action;
    notifyListeners();
    try {
      return await task();
    } finally {
      _action = null;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
