import 'dispute_attempt.dart';
import 'expense_dispute.dart';

enum DisputeFailureKind { authorRequired, requestFailed }

class DisputeFailure implements Exception {
  const DisputeFailure(this.kind, {required this.statusCode});

  final DisputeFailureKind kind;
  final int statusCode;
}

abstract interface class DisputesRepository {
  /// Reads the current dispute from the expense. The API omits closed disputes.
  Future<ExpenseDispute?> load();

  /// Returns the current dispute after rereading the expense.
  /// Reuse [attempt] when retrying the same operation.
  Future<ExpenseDispute?> open(OpenDisputeAttempt attempt);

  /// Returns the current dispute after rereading the expense, or the closed
  /// dispute returned by a successful resolve when no newer dispute is open.
  /// Reuse [attempt] when retrying the same operation.
  Future<ExpenseDispute?> resolve(ResolveDisputeAttempt attempt);
}
