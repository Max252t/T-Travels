import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../receipts/presentation/receipt_screen.dart';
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
    required this.onExpenseDeleted,
    required this.onEditSessionChanged,
    this.onOpenDispute,
    this.unresolvedEdit,
    this.currentUserId,
    this.isOrganizer = false,
  });

  final ExpensesRepository repository;
  final String expenseId;
  final ValueListenable<Map<String, String>> memberNames;
  final ValueChanged<Expense> onExpenseChanged;
  final VoidCallback onExpenseDeleted;
  final ValueChanged<ExpenseEditSession> onEditSessionChanged;
  final Future<void> Function()? onOpenDispute;
  final ExpenseEditSession? unresolvedEdit;
  final String? currentUserId;
  final bool isOrganizer;

  @override
  State<ExpenseDetailsScreen> createState() => _ExpenseDetailsScreenState();
}

class _ExpenseDetailsScreenState extends State<ExpenseDetailsScreen> {
  static const _deleteFailure = 'Не удалось подтвердить удаление расхода.';
  late Future<ExpenseEditSession> _session = _load();
  bool _deleting = false;
  String? _deleteError;

  Future<ExpenseEditSession> _load() async {
    if (widget.unresolvedEdit case final session?) {
      if (session.awaitingRefresh) return session;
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
    if (session.expense == null) {
      _returnAfterRemoval();
      return;
    }
    if (changed == null) return;
    setState(() {});
    widget.onExpenseChanged(changed);
  }

  void _returnAfterRemoval() {
    widget.onExpenseDeleted();
    Navigator.of(context).pop();
  }

  void _openReceipt(ExpenseEditSession session, Expense expense, bool canEdit) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ReceiptScreen(
          tripId: expense.tripId,
          expenseId: expense.id,
          initialReceipt: expense.receipt,
          canEdit: canEdit,
          expenseTitle: expense.details.title,
          expenseDate: expense.details.date,
          onChanged: (receipt) {
            if (!mounted) return;
            final updated = session.updateReceipt(receipt);
            setState(() {});
            widget.onExpenseChanged(updated);
          },
        ),
      ),
    );
  }

  Future<void> _openDispute() async {
    await widget.onOpenDispute!();
    if (mounted) _reload();
  }

  void _reload() => setState(() {
    _session = _load();
  });

  Future<void> _confirmDelete(ExpenseEditSession session) async {
    final title = session.expense!.details.title;
    final confirmed = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x7A12171C),
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 26, vertical: 24),
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: cardRadius),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                'Удалить расход?',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              Text(
                '«$title» исчезнет из списка расходов. Доли и баланс поездки будут пересчитаны.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFCE6E3),
                  foregroundColor: const Color(0xFF872B25),
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Удалить'),
              ),
              FilledButton(
                style: secondaryButtonStyle,
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Отмена'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && confirmed == true) {
      await _runDeleteAction(session, session.delete);
    }
  }

  Future<void> _runDeleteAction(
    ExpenseEditSession session,
    Future<void> Function() action,
  ) async {
    if (_deleting) return;
    setState(() {
      _deleting = true;
      _deleteError = null;
    });
    try {
      await action();
      if (!mounted) return;
      if (session.expense == null) {
        _returnAfterRemoval();
      }
    } on ExpenseRequestFailure catch (failure) {
      if (mounted) {
        _deleteError = failure.code == 'EXPENSE_DISPUTE_OPEN'
            ? 'Расход нельзя удалить, пока по нему открыт спор.'
            : failure.message ?? _deleteFailure;
      }
    } catch (_) {
      if (mounted) _deleteError = _deleteFailure;
    } finally {
      if (mounted) {
        widget.onEditSessionChanged(session);
        setState(() => _deleting = false);
      }
    }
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
        final conflict = session.conflict;
        final visible = conflict?.attemptedEdit == null
            ? conflict?.latest ?? expense
            : expense;
        return ValueListenableBuilder(
          valueListenable: widget.memberNames,
          builder: (_, names, _) => _buildDetails(session, visible, names),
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
                    onRetry: _reload,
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
    final conflict = session.conflict;
    final deleteConflict = conflict != null && conflict.attemptedEdit == null;
    final latest = deleteConflict ? conflict.latest : null;
    final canManage = _canEdit(expense);
    final busy = _deleting || session.pendingDelete || deleteConflict;
    final canEditReceipt =
        canManage && !busy && !session.canRetry && conflict == null;
    return PopScope(
      canPop: !_deleting,
      child: Scaffold(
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
                  if (expense.receipt case final receipt?)
                    TripSurface(
                      onTap: _deleting
                          ? null
                          : () =>
                                _openReceipt(session, expense, canEditReceipt),
                      child: ListTile(
                        leading: const DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0xFFECEEF0),
                            borderRadius: BorderRadius.all(Radius.circular(12)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(10),
                            child: Icon(Icons.receipt_long_outlined, size: 20),
                          ),
                        ),
                        title: Text('Фото чека', style: text.labelLarge),
                        subtitle: Text(
                          'Чек от ${MaterialLocalizations.of(context).formatShortMonthDay(receipt.updatedAt.toLocal())}',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                      ),
                    )
                  else if (canManage)
                    FilledButton(
                      style: secondaryButtonStyle,
                      onPressed: canEditReceipt
                          ? () => _openReceipt(session, expense, true)
                          : null,
                      child: const Text('Добавить чек'),
                    ),
                  if (_deleteError case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (deleteConflict)
                    TripSurface(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: 8,
                        children: [
                          Text(
                            'Расход уже был изменён',
                            style: text.titleMedium,
                          ),
                          if (latest != null)
                            Text('Сверьте актуальный расход перед удалением.'),
                          FilledButton(
                            onPressed: _deleting
                                ? null
                                : latest == null
                                ? () => _runDeleteAction(
                                    session,
                                    session.reloadConflict,
                                  )
                                : () {
                                    session.acknowledgeConflict();
                                    widget.onExpenseChanged(session.expense!);
                                    widget.onEditSessionChanged(session);
                                    setState(() => _deleteError = null);
                                  },
                            child: Text(
                              latest == null
                                  ? 'Загрузить актуальный расход'
                                  : 'Я сверил данные',
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (canManage)
                    FilledButton(
                      style: secondaryButtonStyle,
                      onPressed: busy ? null : () => _openEditor(session),
                      child: const Text('Редактировать расход'),
                    ),
                  if (widget.onOpenDispute != null)
                    FilledButton(
                      style: secondaryButtonStyle,
                      onPressed: busy || session.canRetry || conflict != null
                          ? null
                          : _openDispute,
                      child: Text(
                        dispute != null && dispute.resolvedAt == null
                            ? 'Открытый спор'
                            : 'Оспорить расход',
                      ),
                    ),
                  if (canManage && !deleteConflict)
                    FilledButton(
                      style: secondaryButtonStyle,
                      onPressed:
                          _deleting ||
                              (session.canRetry && !session.pendingDelete) ||
                              conflict != null
                          ? null
                          : session.pendingDelete
                          ? () => _runDeleteAction(session, session.retry)
                          : () => _confirmDelete(session),
                      child: Text(
                        _deleting
                            ? 'Удаляем…'
                            : session.pendingDelete
                            ? 'Повторить удаление'
                            : 'Удалить расход',
                      ),
                    ),
                  FilledButton(
                    style: secondaryButtonStyle,
                    onPressed: _deleting
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('К расходам'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
