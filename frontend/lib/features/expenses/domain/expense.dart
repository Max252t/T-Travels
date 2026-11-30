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

class ExpenseInput {
  ExpenseInput(this.details, Iterable<String> participantIds)
    : participantIds = List.unmodifiable(participantIds.toList()..sort());

  final ExpenseDetails details;
  final List<String> participantIds;
}
