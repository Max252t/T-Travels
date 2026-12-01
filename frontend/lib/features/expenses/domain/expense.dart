typedef ExpenseDetails = ({
  String title,
  int amountKopecks,
  DateTime date,
  String category,
  String payerId,
});

typedef ExpenseMember = ({String id, String name});
typedef ExpenseShare = ({String memberId, int amountKopecks});

class Expense {
  const Expense({
    required this.id,
    required this.details,
    required this.shares,
  });

  final String id;
  final ExpenseDetails details;
  final List<ExpenseShare> shares;
}

enum ExpenseSplitType { equal, exact, percentage }

class ExpenseInput {
  ExpenseInput(this.details, this.splitType, Map<String, int?> shares)
    : shares = Map.unmodifiable({
        for (final id in shares.keys.toList()..sort()) id: shares[id],
      });

  final ExpenseDetails details;
  final ExpenseSplitType splitType;

  /// Values are kopecks for exact, basis points for percentage,
  /// and null for equal.
  final Map<String, int?> shares;
}
