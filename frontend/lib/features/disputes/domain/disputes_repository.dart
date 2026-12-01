import '../../expenses/domain/expense.dart';
import 'dispute_attempt.dart';
import 'expense_dispute.dart';

typedef DisputeExpense = ({
  String title,
  int amountKopecks,
  List<ExpenseShare> shares,
  ExpenseDispute? dispute,
});

enum DisputeFailureKind { authorRequired, requestFailed }

class DisputeFailure implements Exception {
  const DisputeFailure(this.kind, {required this.statusCode});

  final DisputeFailureKind kind;
  final int statusCode;
}

class DisputeRefreshFailed implements Exception {
  const DisputeRefreshFailed(this.cause);

  final Object cause;
}

abstract interface class DisputesRepository {
  /// Reads the expense and its current dispute together.
  Future<DisputeExpense> load();

  /// Returns the refreshed expense and its current dispute.
  /// Reuse [attempt] when retrying the same operation.
  Future<DisputeExpense> open(OpenDisputeAttempt attempt);

  /// Returns the refreshed expense. If no newer dispute is open, it includes
  /// the closed dispute from a successful resolution.
  /// Reuse [attempt] when retrying the same operation.
  Future<DisputeExpense> resolve(ResolveDisputeAttempt attempt);
}
