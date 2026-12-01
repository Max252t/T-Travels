import 'expense.dart';

typedef ExpensePage = ({List<Expense> expenses, String revision});

class ExpenseSnapshotChanged implements Exception {
  const ExpenseSnapshotChanged();
}

class ExpenseRequestFailure implements Exception {
  const ExpenseRequestFailure(this.statusCode, {this.code, this.message});

  final int statusCode;
  final String? code;
  final String? message;

  bool get isVersionConflict => statusCode == 409 && code == 'VERSION_CONFLICT';
}

abstract interface class ExpensesRepository {
  Future<ExpensePage> listExpenses({
    required int limit,
    required int offset,
    String? revision,
  });

  Future<List<ExpenseMember>> listMembers();

  Future<Expense> createExpense(
    ExpenseInput input, {
    required String idempotencyKey,
  });

  Future<Expense> getExpense(String expenseId);

  Future<Expense> updateExpense(
    Expense previous,
    ExpenseInput input, {
    required String idempotencyKey,
  });

  Future<void> deleteExpense(
    String expenseId, {
    required int version,
    required String idempotencyKey,
  });
}
