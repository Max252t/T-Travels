import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../application/expense_edit_session.dart';
import '../domain/expense.dart';
import '../domain/expenses_repository.dart';
import 'create_expense_screen.dart';
import 'expense_categories.dart';

class ExpenseDetailsScreen extends StatefulWidget {
  const ExpenseDetailsScreen({
    super.key,
    required this.repository,
    required this.expenseId,
    required this.memberNames,
    required this.onExpenseChanged,
    required this.onEditSessionChanged,
    this.unresolvedEdit,
    this.currentUserId,
    this.isOrganizer = false,
  });

  final ExpensesRepository repository;
  final String expenseId;
  final ValueListenable<Map<String, String>> memberNames;
  final ValueChanged<Expense> onExpenseChanged;
  final ValueChanged<ExpenseEditSession> onEditSessionChanged;
  final ExpenseEditSession? unresolvedEdit;
  final String? currentUserId;
  final bool isOrganizer;

  @override
  State<ExpenseDetailsScreen> createState() => _ExpenseDetailsScreenState();
}

class _ExpenseDetailsScreenState extends State<ExpenseDetailsScreen> {
  late Future<ExpenseEditSession> _session = _load();

  Future<ExpenseEditSession> _load() async {
    if (widget.unresolvedEdit case final session?) {
      try {
        await session.refresh();
      } catch (_) {
        // The outstanding request can still be retried if the read failed.
      }
      return session;
    }
    final expense = await widget.repository.getExpense(widget.expenseId);
    return ExpenseEditSession(widget.repository, expense);
  }

  Future<void> _openEditor(ExpenseEditSession session) async {
    final changed = await Navigator.of(context).push<Expense>(
      MaterialPageRoute(
        builder: (_) => ExpenseFormScreen.edit(
          repository: widget.repository,
          edit: session,
        ),
      ),
    );
    if (!mounted) return;
    widget.onEditSessionChanged(session);
    if (changed == null) return;
    setState(() {});
    widget.onExpenseChanged(changed);
  }

  bool _canEdit(Expense expense) {
    final userId = widget.currentUserId;
    return userId != null &&
        expense.canManage(userId: userId, isOrganizer: widget.isOrganizer);
  }

  String _amount(int kopecks) => '${formatRubleAmount(kopecks)}\u00a0₽';

  @override
  Widget build(BuildContext context) => FutureBuilder<ExpenseEditSession>(
    future: _session,
    builder: (context, snapshot) {
      final session = snapshot.data;
      final expense = session?.expense;
      if (snapshot.connectionState == ConnectionState.done &&
          session != null &&
          expense != null) {
        return ValueListenableBuilder(
          valueListenable: widget.memberNames,
          builder: (_, names, _) => _buildDetails(session, expense, names),
        );
      }
      return Scaffold(
        appBar: const TripAppBar('Детали расхода'),
        body: snapshot.hasError
            ? ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  TripLoadError(
                    message: 'Не удалось загрузить расход',
                    onRetry: () => setState(() => _session = _load()),
                  ),
                ],
              )
            : const Center(child: CircularProgressIndicator()),
      );
    },
  );

  Widget _buildDetails(
    ExpenseEditSession session,
    Expense expense,
    Map<String, String> memberNames,
  ) {
    String name(String id) => memberNames[id] ?? 'Участник';
    final details = expense.details;
    final date = MaterialLocalizations.of(context)
        .formatShortDate(details.date);
    final category = expenseCategories[details.category] ?? details.category;
    final text = Theme.of(context).textTheme;
    final dispute = expense.dispute;
    return Scaffold(
      appBar: TripAppBar(
        details.title,
        subtitle: '$date · $category · Оплатил ${name(details.payerId)}',
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Column(
              spacing: 10,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TripSurface(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 8,
                    children: [
                      Text(
                        dispute != null && dispute.resolvedAt == null
                            ? 'ОТКРЫТ СПОР'
                            : 'ПОДТВЕРЖДЁН',
                        style: text.labelMedium,
                      ),
                      Text(
                        _amount(details.amountKopecks),
                        style: text.displaySmall,
                      ),
                      for (final share in expense.shares)
                        Row(
                          spacing: 8,
                          children: [
                            Expanded(
                              child: Text(
                                name(share.memberId),
                                style: text.bodySmall,
                              ),
                            ),
                            if (share.basisPoints case final points?)
                              Text(
                                '${formatRubleAmount(points)} %',
                                style: text.bodySmall,
                              ),
                            Text(
                              _amount(share.amountKopecks),
                              style: text.bodySmall,
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                if (expense.description case final description?
                    when description.isNotEmpty)
                  TripSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Text('Описание', style: text.bodySmall),
                        Text(description),
                      ],
                    ),
                  ),
                if (_canEdit(expense))
                  FilledButton(
                    style: secondaryButtonStyle,
                    onPressed: () => _openEditor(session),
                    child: const Text('Редактировать расход'),
                  ),
                FilledButton(
                  style: secondaryButtonStyle,
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('К расходам'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
