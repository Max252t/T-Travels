import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/api_scope.dart';
import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../disputes/data/http_disputes_repository.dart';
import '../../disputes/presentation/expense_dispute_screen.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../application/expense_edit_session.dart';
import '../domain/expense.dart';
import '../domain/expense_draft.dart';
import '../domain/expenses_repository.dart';
import 'create_expense_screen.dart';
import 'expense_categories.dart';
import 'expense_details_screen.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({
    super.key,
    required this.repository,
    required this.tripId,
    required this.tripName,
    this.currentUserId,
    this.appBar,
    this.drafts,
    this.isOrganizer = false,
  });

  final ExpensesRepository repository;
  final String tripId;
  final String tripName;
  final String? currentUserId;
  final PreferredSizeWidget? appBar;
  final ExpenseDraftStore? drafts;
  final bool isOrganizer;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const _pageSize = 20;

  final _scroll = ScrollController();
  final _unresolvedEdits = <String, ExpenseEditSession>{};
  late final _drafts = widget.drafts ?? ExpenseDraftStore();
  List<Expense> _expenses = [];
  final _memberNames = ValueNotifier<Map<String, String>>({});
  String? _revision;
  int _nextOffset = 0;
  int _generation = 0;
  bool _hasMore = false;
  bool _loadingFirst = false;
  bool _loadingMore = false;
  bool _firstFailed = false;
  bool _moreFailed = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _memberNames.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final generation = ++_generation;
    setState(() {
      _loadingFirst = true;
      _loadingMore = false;
      _firstFailed = false;
      _moreFailed = false;
    });
    unawaited(_loadMemberNames(generation));
    try {
      final page = await widget.repository.listExpenses(
        limit: _pageSize,
        offset: 0,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _expenses = page.expenses;
        _revision = page.revision;
        _nextOffset = page.expenses.length;
        _hasMore = page.expenses.length == _pageSize;
        _loadingFirst = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _firstFailed = true;
        _loadingFirst = false;
      });
    }
  }

  Future<void> _loadMemberNames(int generation) async {
    try {
      final members = await widget.repository.listMembers();
      if (!mounted || generation != _generation) return;
      setState(
        () => _memberNames.value = {
          for (final member in members) member.id: member.name,
        },
      );
    } catch (_) {
      // Expense amounts remain available when member names cannot be refreshed.
    }
  }

  Future<void> _loadMore() async {
    if (_loadingFirst || _loadingMore || _firstFailed || !_hasMore) return;
    final generation = _generation;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final page = await widget.repository.listExpenses(
        limit: _pageSize,
        offset: _nextOffset,
        revision: _revision!,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _expenses = [..._expenses, ...page.expenses];
        _nextOffset += page.expenses.length;
        _hasMore = page.expenses.length == _pageSize;
        _loadingMore = false;
      });
    } on ExpenseSnapshotChanged {
      if (mounted && generation == _generation) {
        if (_scroll.hasClients) _scroll.jumpTo(0);
        await _reload();
      }
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _moreFailed = true;
        _loadingMore = false;
      });
    }
  }

  Future<void> _openForm({bool startOver = false}) async {
    final draft = (startOver ? null : _drafts.pending) ?? ExpenseDraft();
    final expense = await Navigator.of(context).push<Expense>(
      MaterialPageRoute(
        builder: (_) => ExpenseFormScreen.create(
          repository: widget.repository,
          draft: draft,
        ),
      ),
    );
    if (!mounted) return;
    if (expense != null) {
      if (_scroll.hasClients) _scroll.jumpTo(0);
      setState(() {
        _drafts.pending = null;
        _expenses = [
          expense,
          ..._expenses.where((item) => item.id != expense.id),
        ];
      });
    } else if (draft.lastInput != null) {
      _drafts.pending = draft;
    }
    if (expense != null || draft.lastInput != null) await _reload();
  }

  Future<void> _openDispute(String expenseId, String userId) async {
    final api = ApiScope.of(context);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExpenseDisputeScreen(
          repository: HttpDisputesRepository(
            api.client,
            api.baseUri,
            tripId: widget.tripId,
            expenseId: expenseId,
          ),
          memberNames: _memberNames.value,
          currentUserId: userId,
          backLabel: 'К расходу',
        ),
      ),
    );
    if (mounted) await _reload();
  }

  void _openDetails(Expense expense) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExpenseDetailsScreen(
          repository: widget.repository,
          expenseId: expense.id,
          memberNames: _memberNames,
          currentUserId: widget.currentUserId,
          isOrganizer: widget.isOrganizer,
          onExpenseChanged: _expenseChanged,
          onExpenseDeleted: () => _expenseDeleted(expense.id),
          onOpenDispute: widget.currentUserId == null
              ? null
              : () => _openDispute(expense.id, widget.currentUserId!),
          unresolvedEdit: _unresolvedEdits[expense.id],
          onEditSessionChanged: (session) {
            if (session.canRetry || session.conflict != null) {
              _unresolvedEdits[expense.id] = session;
            } else {
              _unresolvedEdits.remove(expense.id);
            }
          },
        ),
      ),
    );
  }

  void _expenseChanged(Expense expense) {
    if (!mounted) return;
    setState(() {
      _expenses = [
        for (final item in _expenses)
          if (item.id == expense.id) expense else item,
      ];
    });
    unawaited(_reload());
  }

  void _expenseDeleted(String id) {
    if (!mounted) return;
    setState(
      () => _expenses = _expenses.where((item) => item.id != id).toList(),
    );
    unawaited(_reload());
  }

  @override
  Widget build(BuildContext context) {
    final resume = _drafts.pending != null;
    return Scaffold(
      appBar: widget.appBar ?? TripAppBar('Расходы', subtitle: widget.tripName),
      body: SafeArea(
        top: false,
        bottom: false,
        child: _loadingFirst && _expenses.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(onRefresh: _reload, child: _buildList()),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            FilledButton(
              onPressed: _openForm,
              child: Text(resume ? 'Продолжить добавление' : 'Добавить расход'),
            ),
            if (resume)
              FilledButton(
                style: secondaryButtonStyle,
                onPressed: () => _openForm(startOver: true),
                child: const Text('Начать новый расход'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildList() => ListView.separated(
    controller: _scroll,
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    itemCount: _expenses.length + 1,
    separatorBuilder: (_, _) => const SizedBox(height: 12),
    itemBuilder: (context, index) {
      if (index == _expenses.length) return _buildListStatus();
      final expense = _expenses[index];
      return _ExpenseCard(
        key: ValueKey(expense.id),
        expense: expense,
        memberNames: _memberNames.value,
        onTap: () => _openDetails(expense),
      );
    },
  );

  Widget _buildListStatus() {
    if (_firstFailed) {
      return TripLoadError(
        message: 'Не удалось загрузить расходы',
        onRetry: _reload,
      );
    }
    if (_moreFailed) {
      return TripLoadError(
        message: 'Не удалось загрузить следующие расходы',
        onRetry: _loadMore,
      );
    }
    if (_loadingMore || _loadingFirst) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_hasMore) {
      return FilledButton(
        style: secondaryButtonStyle,
        onPressed: _loadMore,
        child: const Text('Загрузить ещё'),
      );
    }
    if (_expenses.isEmpty) {
      return TripSurface(
        padding: const EdgeInsets.all(18),
        child: Text(
          'Пока нет расходов',
          style: Theme.of(context).textTheme.titleMedium,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({
    super.key,
    required this.expense,
    required this.memberNames,
    required this.onTap,
  });

  final Expense expense;
  final Map<String, String> memberNames;
  final VoidCallback onTap;

  String _memberName(String id) => memberNames[id] ?? 'Участник';
  String _amount(int kopecks) => '${formatRubleAmount(kopecks)}\u00a0₽';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final details = expense.details;
    final date = MaterialLocalizations.of(context)
        .formatCompactDate(details.date);
    final category = expenseCategories[details.category] ?? details.category;
    return TripSurface(
      padding: const EdgeInsets.all(16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            spacing: 12,
            children: [
              Expanded(child: Text(details.title, style: text.titleMedium)),
              Text(_amount(details.amountKopecks), style: text.titleMedium),
            ],
          ),
          Text('$category · $date', style: text.bodySmall),
          Text(
            'Оплатил ${_memberName(details.payerId)}',
            style: text.bodySmall,
          ),
          const Divider(height: 16),
          for (final share in expense.shares)
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Text(
                    _memberName(share.memberId),
                    style: text.bodyMedium,
                  ),
                ),
                Text(_amount(share.amountKopecks), style: text.bodyMedium),
              ],
            ),
        ],
      ),
    );
  }
}
