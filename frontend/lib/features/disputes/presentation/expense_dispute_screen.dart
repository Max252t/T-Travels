import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/dispute_attempt.dart';
import '../domain/disputes_repository.dart';
import '../domain/expense_dispute.dart';

class ExpenseDisputeScreen extends StatefulWidget {
  const ExpenseDisputeScreen({
    super.key,
    required this.repository,
    required this.memberNames,
    required this.currentUserId,
    this.backLabel = 'К деталям расхода',
  });

  final DisputesRepository repository;
  final Map<String, String> memberNames;
  final String currentUserId;
  final String backLabel;

  @override
  State<ExpenseDisputeScreen> createState() => _ExpenseDisputeScreenState();
}

class _ExpenseDisputeScreenState extends State<ExpenseDisputeScreen> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  DisputeExpense? _expense;
  ExpenseDispute? _dispute;
  OpenDisputeAttempt? _openAttempt;
  ResolveDisputeAttempt? _resolveAttempt;
  bool _loading = true;
  bool _loadFailed = false;
  bool _sending = false;
  bool _confirming = false;
  bool _closed = false;
  bool _refreshPending = false;
  String? _feedback;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final current = await widget.repository.load();
      if (!mounted) return;
      setState(() {
        _expense = current;
        _dispute = current.dispute;
        _closed = current.dispute?.isOpen == false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _loading = false;
      });
    }
  }

  void _retryLoad() {
    setState(() {
      _loadFailed = false;
      _loading = true;
    });
    _load();
  }

  Future<void> _open() async {
    if (_sending || (!_refreshPending && !_form.currentState!.validate())) {
      return;
    }
    FocusScope.of(context).unfocus();
    final reason = _reason.text.trim();
    if (!_refreshPending && _openAttempt?.reason != reason) {
      _openAttempt = OpenDisputeAttempt(reason);
    }
    await _submit(() => widget.repository.open(_openAttempt!));
  }

  Future<void> _prepareResolution(ExpenseDispute dispute) async {
    if (_sending) return;
    setState(() {
      _sending = true;
      _feedback = null;
    });
    try {
      final expense = await widget.repository.load();
      if (!mounted) return;
      final current = expense.dispute;
      setState(() {
        _expense = expense;
        _dispute = current ?? dispute;
        _closed = current == null || !current.isOpen;
        _confirming =
            current != null &&
            current.id == dispute.id &&
            current.canResolve(widget.currentUserId);
        _sending = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _feedback = 'Не удалось обновить расход. Повторите попытку.';
      });
    }
  }

  Future<void> _resolve(ExpenseDispute dispute) async {
    if (_sending || !dispute.canResolve(widget.currentUserId)) return;
    if (_resolveAttempt?.disputeId != dispute.id) {
      _resolveAttempt = ResolveDisputeAttempt(disputeId: dispute.id);
    }
    await _submit(
      () => widget.repository.resolve(_resolveAttempt!),
      resolving: dispute,
    );
  }

  Future<void> _submit(
    Future<DisputeExpense> Function() send, {
    ExpenseDispute? resolving,
  }) async {
    setState(() {
      _sending = true;
      _feedback = null;
    });
    try {
      final expense = await send();
      if (!mounted) return;
      final current = expense.dispute;
      if (current == null && resolving == null) _reason.clear();
      setState(() {
        _expense = expense;
        _closed =
            current?.isOpen == false || (current == null && resolving != null);
        _dispute = current ?? resolving;
        _openAttempt = null;
        _resolveAttempt = null;
        _sending = false;
        _confirming = false;
        _refreshPending = false;
        if (current == null && resolving == null) {
          _feedback = 'Сейчас у расхода нет открытого спора.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _refreshPending = error is DisputeRefreshFailed;
        _feedback = _refreshPending
            ? 'Не удалось обновить расход. Повторите загрузку.'
            : error is DisputeFailure &&
                  error.kind == DisputeFailureKind.authorRequired
            ? 'Закрыть спор может только его автор.'
            : 'Не удалось отправить запрос. Повторите попытку.';
      });
    }
  }

  void _toggleConfirmation() {
    setState(() {
      _confirming = !_confirming;
      _feedback = null;
    });
  }

  String _memberName(String userId) =>
      widget.memberNames[userId] ??
      (userId == widget.currentUserId ? 'Вы' : 'Участник поездки');

  String _amount(int kopecks) => '${formatRubleAmount(kopecks)} ₽';

  @override
  Widget build(BuildContext context) {
    final expense = _expense;
    final dispute = _dispute;
    final title = _confirming
        ? 'Решение по спору'
        : dispute == null
        ? 'Оспорить расход'
        : expense!.title;
    final subtitle = _confirming
        ? expense!.title
        : expense != null && dispute == null
        ? '${expense.title} · ${_amount(expense.amountKopecks)}'
        : null;

    return PopScope(
      canPop: !_sending && (!_confirming || _refreshPending),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _confirming && !_sending) _toggleConfirmation();
      },
      child: Theme(
        data: Theme.of(context).copyWith(
          scaffoldBackgroundColor: dispute == null
              ? Colors.white
              : const Color(0xFFF6F7F8),
        ),
        child: Scaffold(
          appBar: TripAppBar(title, subtitle: subtitle),
          body: SafeArea(
            top: false,
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _loadFailed
                ? ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      TripLoadError(
                        message: 'Не удалось загрузить спор',
                        onRetry: _retryLoad,
                      ),
                    ],
                  )
                : Form(
                    key: _form,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 10,
                          children: dispute == null
                              ? _openForm(context, expense!)
                              : _disputeContent(context, expense!, dispute),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  List<Widget> _openForm(BuildContext context, DisputeExpense expense) => [
    const _DisputeNotice(
      title: 'Текущие доли действуют',
      message: 'После отправки расход будет отмечен как спорный.',
    ),
    TripSurface(
      child: TextFormField(
        controller: _reason,
        enabled: !_sending && !_refreshPending,
        minLines: 2,
        maxLines: 5,
        decoration: const InputDecoration(labelText: 'Причина'),
        validator: (value) => OpenDisputeAttempt.isValidReason(value ?? '')
            ? null
            : 'Введите причину от 1 до 1000 символов',
      ),
    ),
    _shares(context, expense, title: 'Исходные доли'),
    if (_feedback case final feedback?) Text(feedback),
    FilledButton(
      onPressed: _sending ? null : _open,
      child: Text(
        _refreshPending
            ? 'Повторить загрузку'
            : _sending
            ? 'Открываем спор…'
            : 'Открыть спор',
      ),
    ),
  ];

  List<Widget> _disputeContent(
    BuildContext context,
    DisputeExpense expense,
    ExpenseDispute dispute,
  ) {
    final notice = _DisputeNotice(
      title: _closed ? 'Спор закрыт' : 'Расход оспорен',
      message: '${_memberName(dispute.authorId)}: «${dispute.reason}»',
      closed: _closed,
    );
    final canResolve = !_closed && dispute.canResolve(widget.currentUserId);
    if (_confirming) {
      return [
        notice,
        const _DisputeNotice(
          title: 'Текущие доли действуют',
          message: 'После закрытия спора доли сохранятся.',
        ),
        _shares(
          context,
          expense,
          title: 'Подтверждённые доли',
          emphasized: true,
        ),
        if (_feedback case final feedback?) Text(feedback),
        FilledButton(
          onPressed: _sending ? null : () => _resolve(dispute),
          child: Text(
            _refreshPending
                ? 'Повторить загрузку'
                : _sending
                ? 'Закрываем спор…'
                : 'Закрыть спор',
          ),
        ),
      ];
    }
    return [
      if (_closed) notice,
      _shares(context, expense, title: 'Подтверждённые доли', emphasized: true),
      if (!_closed) notice,
      if (_feedback case final feedback?) Text(feedback),
      if (canResolve)
        FilledButton(
          onPressed: _sending ? null : () => _prepareResolution(dispute),
          child: const Text('Принять решение'),
        ),
      FilledButton(
        style: secondaryButtonStyle,
        onPressed: _sending ? null : () => Navigator.of(context).pop(),
        child: Text(widget.backLabel),
      ),
    ];
  }

  Widget _shares(
    BuildContext context,
    DisputeExpense expense, {
    required String title,
    bool emphasized = false,
  }) {
    final text = Theme.of(context).textTheme;
    final shares = expense.shares
        .map(
          (share) =>
              '${_memberName(share.memberId)} · ${_amount(share.amountKopecks)}',
        )
        .join('  ·  ');
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(
          emphasized ? title.toUpperCase() : title,
          style: text.labelMedium?.copyWith(
            color: emphasized ? const Color(0xFFFFDD2D) : null,
          ),
        ),
        if (emphasized)
          Text(
            _amount(expense.amountKopecks),
            style: text.headlineSmall?.copyWith(color: Colors.white),
          ),
        if (shares.isNotEmpty)
          Text(
            shares,
            style: text.bodySmall?.copyWith(
              color: emphasized ? Colors.white : null,
            ),
          ),
      ],
    );
    const padding = EdgeInsets.all(16);
    return emphasized
        ? DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF242424),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(padding: padding, child: content),
          )
        : TripSurface(padding: padding, child: content);
  }
}

class _DisputeNotice extends StatelessWidget {
  const _DisputeNotice({
    required this.title,
    required this.message,
    this.closed = false,
  });

  final String title;
  final String message;
  final bool closed;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: closed ? const Color(0xFFECEEF0) : const Color(0xFFFFF1CD),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(title, style: text.labelLarge),
            Text(message, style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}
