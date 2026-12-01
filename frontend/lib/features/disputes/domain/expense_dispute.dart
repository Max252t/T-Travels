class ExpenseDispute {
  const ExpenseDispute({
    required this.id,
    required this.expenseId,
    required this.authorId,
    required this.reason,
    required this.createdAt,
    required this.resolvedAt,
  });

  factory ExpenseDispute.fromJson(Map<String, dynamic> dispute) {
    final resolvedAt = dispute['resolved_at'] as String?;
    return ExpenseDispute(
      id: dispute['id'] as String,
      expenseId: dispute['expense_id'] as String,
      authorId: dispute['created_by'] as String,
      reason: dispute['reason'] as String,
      createdAt: DateTime.parse(dispute['created_at'] as String),
      resolvedAt: resolvedAt == null ? null : DateTime.parse(resolvedAt),
    );
  }

  final String id;
  final String expenseId;
  final String authorId;
  final String reason;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  bool get isOpen => resolvedAt == null;

  bool canResolve(String userId) => isOpen && authorId == userId;
}
