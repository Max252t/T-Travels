import '../domain/expense_draft.dart';
import 'expense_edit_session.dart';

/// Drafts for one trip, retained across its expense screens.
class ExpenseDraftStore {
  ExpenseDraft? pending;
  final _unresolvedEdits = <String, ExpenseEditSession>{};

  ExpenseEditSession? unresolvedEdit(String expenseId) =>
      _unresolvedEdits[expenseId];

  void retainEdit(String expenseId, ExpenseEditSession session) {
    if (session.canRetry || session.conflict != null) {
      _unresolvedEdits[expenseId] = session;
    } else {
      _unresolvedEdits.remove(expenseId);
    }
  }
}
