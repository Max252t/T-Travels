import 'package:uuid/uuid.dart';

import '../domain/expense.dart';
import '../domain/expenses_repository.dart';

/// Keeps one expense's in-flight change stable across network retries.
class ExpenseEditSession {
  ExpenseEditSession(this._repository, Expense expense) : _expense = expense;

  final ExpensesRepository _repository;
  Expense? _expense;
  _ExpenseMutation? _pending;
  ExpenseEditConflict? _conflict;
  bool _busy = false;
  bool _awaitingRefresh = false;

  Expense? get expense => _expense;
  ExpenseEditConflict? get conflict => _conflict;
  ExpenseInput? get pendingEdit => _pending?.input;
  bool get pendingDelete => _pending != null && _pending!.input == null;
  bool get awaitingRefresh => _awaitingRefresh;
  bool get canRetry => (_pending != null || _awaitingRefresh) && !_busy;

  Expense updateReceipt(ExpenseReceipt? receipt) {
    final expense = _expense!.withReceipt(receipt);
    _expense = expense;
    return expense;
  }

  Future<void> refresh() async {
    final expense = _expense;
    if (_busy || expense == null) {
      throw StateError('The expense is unavailable for refresh');
    }
    _busy = true;
    try {
      if (_conflict != null) {
        await _reloadConflict();
      } else {
        await _readLatest(expense.id);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> save(ExpenseInput input) => _start(input);

  Future<void> delete() => _start(null);

  Future<void> _start(ExpenseInput? input) {
    final expense = _expense;
    if (_busy || canRetry || _conflict != null || expense == null) {
      throw StateError('The previous expense operation must be resolved first');
    }
    _pending = (base: expense, input: input, key: const Uuid().v4());
    return _submitPending(replaying: false);
  }

  Future<void> retry() =>
      _awaitingRefresh ? refresh() : _submitPending(replaying: true);

  Future<void> _submitPending({required bool replaying}) async {
    final pending = _pending;
    if (_busy || pending == null) {
      throw StateError('No expense operation is available to retry');
    }
    _busy = true;
    try {
      await _sendMutation(pending, replaying: replaying);
      if (_awaitingRefresh) {
        await _readLatest(pending.base.id);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _sendMutation(
    _ExpenseMutation pending, {
    required bool replaying,
  }) async {
    final (:base, :input, :key) = pending;
    try {
      if (input == null) {
        await _repository.deleteExpense(
          base.id,
          version: base.version,
          idempotencyKey: key,
        );
        _expense = null;
      } else {
        final updated = await _repository.updateExpense(
          base,
          input,
          idempotencyKey: key,
        );
        if (replaying) {
          // The idempotency response describes the original write.
          _awaitingRefresh = true;
        } else {
          _expense = updated;
        }
      }
      _pending = null;
    } on ExpenseRequestFailure catch (failure) {
      if (failure.isVersionConflict) {
        _pending = null;
        _conflict = (
          previous: pending.base,
          attemptedEdit: pending.input,
          latest: null,
        );
        await _reloadConflict();
      } else {
        if (failure.statusCode >= 400 &&
            failure.statusCode < 500 &&
            failure.statusCode != 408 &&
            failure.statusCode != 429) {
          _pending = null;
        }
        rethrow;
      }
    }
  }

  Future<void> _readLatest(String expenseId) async {
    try {
      _expense = await _repository.getExpense(expenseId);
    } on ExpenseRequestFailure catch (failure) {
      if (!_awaitingRefresh ||
          failure.statusCode != 404 ||
          failure.code != 'EXPENSE_NOT_FOUND') {
        rethrow;
      }
      _expense = null;
    }
    _awaitingRefresh = false;
  }

  Future<void> reloadConflict() async {
    if (_busy || _conflict == null) {
      throw StateError('No expense conflict is available to reload');
    }
    _busy = true;
    try {
      await _reloadConflict();
    } finally {
      _busy = false;
    }
  }

  Future<void> _reloadConflict() async {
    final conflict = _conflict!;
    final latest = await _repository.getExpense(conflict.previous.id);
    _conflict = (
      previous: conflict.previous,
      attemptedEdit: conflict.attemptedEdit,
      latest: latest,
    );
  }

  /// Call after the user reviews the current values against the draft.
  void acknowledgeConflict() {
    final latest = _conflict?.latest;
    if (_busy || latest == null) {
      throw StateError('Load the latest expense before resolving the conflict');
    }
    _expense = latest;
    _conflict = null;
  }
}

typedef ExpenseEditConflict = ({
  Expense previous,
  ExpenseInput? attemptedEdit,
  Expense? latest,
});

typedef _ExpenseMutation = ({Expense base, ExpenseInput? input, String key});
