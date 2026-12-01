import 'expense.dart';

typedef ExpensePage = ({List<Expense> expenses, String revision});

class ExpenseSnapshotChanged implements Exception {
  const ExpenseSnapshotChanged();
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
}
