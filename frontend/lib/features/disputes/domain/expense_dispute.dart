class ExpenseDispute {
  const ExpenseDispute({
    required this.id,
    required this.expenseId,
    required this.authorId,
    required this.reason,
    required this.createdAt,
    required this.resolvedAt,
  });

  final String id;
  final String expenseId;
  final String authorId;
  final String reason;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  bool get isOpen => resolvedAt == null;

  bool canResolve(String userId) => isOpen && authorId == userId;
}
