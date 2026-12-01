import '../../disputes/domain/expense_dispute.dart';
import '../../receipts/domain/expense_receipt.dart';

export '../../receipts/domain/expense_receipt.dart' show ExpenseReceipt;

typedef ExpenseDetails = ({
  String title,
  int amountKopecks,
  DateTime date,
  String category,
  String payerId,
});

typedef ExpenseMember = ({String id, String name});
typedef ExpenseShare = ({String memberId, int amountKopecks, int? basisPoints});

class Expense {
  const Expense({
    required this.id,
    required this.tripId,
    required this.createdBy,
    required this.version,
    required this.details,
    required this.splitType,
    required this.shares,
    this.description,
    this.receipt,
    this.dispute,
  });

  final String id;
  final String tripId;
  final String createdBy;
  final int version;
  final ExpenseDetails details;
  final ExpenseSplitType splitType;
  final List<ExpenseShare> shares;
  final String? description;
  final ExpenseReceipt? receipt;
  final ExpenseDispute? dispute;

  bool canManage({required String userId, required bool isOrganizer}) =>
      isOrganizer || createdBy == userId;

  Expense withReceipt(ExpenseReceipt? receipt) => Expense(
    id: id,
    tripId: tripId,
    createdBy: createdBy,
    version: version,
    details: details,
    splitType: splitType,
    shares: shares,
    description: description,
    receipt: receipt,
    dispute: dispute,
  );

  ExpenseInput toInput() => ExpenseInput(details, splitType, {
    for (final share in shares)
      share.memberId: switch (splitType) {
        ExpenseSplitType.equal => null,
        ExpenseSplitType.exact => share.amountKopecks,
        ExpenseSplitType.percentage => share.basisPoints,
      },
  }, description: description);
}

enum ExpenseSplitType { equal, exact, percentage }

class ExpenseInput {
  ExpenseInput(
    this.details,
    this.splitType,
    Map<String, int?> shares, {
    this.description,
  }) : shares = Map.unmodifiable({
         for (final id in shares.keys.toList()..sort()) id: shares[id],
       });

  final ExpenseDetails details;
  final ExpenseSplitType splitType;
  final String? description;

  /// Values are kopecks for exact, basis points for percentage,
  /// and null for equal.
  final Map<String, int?> shares;
}
