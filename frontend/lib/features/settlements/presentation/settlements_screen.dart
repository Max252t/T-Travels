import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/settlement_draft.dart';
import '../domain/settlement_payment.dart';
import '../domain/settlements_repository.dart';
import '../domain/trip_settlements.dart';
import 'confirm_settlement_screen.dart';
import 'settlement_history.dart';

typedef _SettlementData = ({
  TripSettlements overview,
  SettlementHistoryPage history,
});

class SettlementsScreen extends StatefulWidget {
  const SettlementsScreen({
    super.key,
    required this.repository,
    required this.tripName,
    this.currentUserId,
  });

  final SettlementsRepository repository;
  final String tripName;
  final String? currentUserId;

  @override
  State<SettlementsScreen> createState() => _SettlementsScreenState();
}

class _SettlementsScreenState extends State<SettlementsScreen> {
  late Future<_SettlementData> _settlements = _loadData();
  final _drafts = <String, SettlementDraft>{};
  bool _formOpen = false;
  String? _paymentNotice;

  Future<_SettlementData> _loadData() async {
    try {
      return await _readData();
    } on SettlementHistorySnapshotChanged {
      return _readData();
    }
  }

  Future<_SettlementData> _readData() async {
    final overview = await widget.repository.load();
    final history = await widget.repository.listHistory(
      limit: settlementHistoryPageSize,
      offset: 0,
      snapshotRevision: overview.snapshotRevision,
    );
    return (overview: overview, history: history);
  }

  Future<void> _reload() async {
    final load = _loadData();
    setState(() {
      _settlements = load;
    });
    try {
      await load;
    } catch (_) {
      // FutureBuilder displays the error. End the refresh indicator as well.
    }
  }

  Future<void> _openPayment(SettlementDraft draft) async {
    if (_formOpen) return;
    _formOpen = true;
    final recipient = draft.transfer.toUserId;
    _drafts[recipient] = draft;
    final result = await Navigator.of(context).push<SettlementConfirmation>(
      MaterialPageRoute(
        builder: (_) => ConfirmSettlementScreen(
          repository: widget.repository,
          draft: draft,
        ),
      ),
    );
    if (!mounted) return;
    setState(() {
      _formOpen = false;
      if (result != null || draft.lastPayment == null) {
        _drafts.remove(recipient);
      }
      _paymentNotice = switch (result) {
        SettlementConfirmation.recorded => 'Погашение записано',
        SettlementConfirmation.recommendationChanged => 'Рекомендации изменились. Проверьте актуальную сумму и подтвердите погашение заново.',
        null => _paymentNotice,
      };
    });
    if (result != null) await _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: TripAppBar('Взаиморасчёты', subtitle: widget.tripName),
    body: SafeArea(
      top: false,
      child: FutureBuilder<_SettlementData>(
        future: _settlements,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final loaded = snapshot.connectionState == ConnectionState.done;
          if (data == null && !loaded) {
            return const Center(child: CircularProgressIndicator());
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (_paymentNotice case final notice?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Semantics(liveRegion: true, child: Text(notice)),
                  ),
                for (final draft in _drafts.values)
                  if (draft.lastPayment != null &&
                      !(data?.overview.transfers.any(
                            (transfer) =>
                                transfer.fromUserId ==
                                    draft.transfer.fromUserId &&
                                transfer.toUserId == draft.transfer.toUserId,
                          ) ??
                          false))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: FilledButton.tonal(
                        style: secondaryButtonStyle,
                        onPressed: loaded ? () => _openPayment(draft) : null,
                        child: Text(
                          'Продолжить погашение · ${draft.transfer.toName}',
                        ),
                      ),
                    ),
                if (data == null)
                  TripLoadError(
                    message: 'Не удалось загрузить взаиморасчёты',
                    onRetry: _reload,
                  )
                else ...[
                  _SettlementContent(
                    data: data.overview,
                    currentUserId: widget.currentUserId,
                    onPay: loaded
                        ? (transfer) => _openPayment(
                            _drafts[transfer.toUserId] ??
                                SettlementDraft(transfer, data.overview),
                          )
                        : null,
                  ),
                  const SizedBox(height: 16),
                  SettlementHistory(
                    key: ObjectKey(data.overview),
                    repository: widget.repository,
                    firstPage: data.history,
                    names: {
                      for (final balance in data.overview.balances)
                        balance.userId: balance.name,
                    },
                    enabled: loaded,
                    onSnapshotChanged: _reload,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _SettlementContent extends StatelessWidget {
  const _SettlementContent({
    required this.data,
    required this.currentUserId,
    required this.onPay,
  });

  final TripSettlements data;
  final String? currentUserId;
  final void Function(SuggestedTransfer)? onPay;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        if (data.hasOpenDisputes)
          Semantics(
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(13),
              decoration: const BoxDecoration(
                color: Color(0xFFEBEDF0),
                borderRadius: BorderRadius.all(Radius.circular(14)),
              ),
              child: Text(
                'В поездке есть спорные расходы',
                style: text.labelLarge,
              ),
            ),
          ),
        TripSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Text('Балансы участников', style: text.titleMedium),
              for (final balance in data.balances)
                _BalanceRow(balance: balance),
            ],
          ),
        ),
        if (data.allSettled)
          Text('Все рассчитались', style: text.titleMedium)
        else ...[
          Text('Рекомендуемые переводы', style: text.titleMedium),
          if (data.transfers.isEmpty)
            Text('Пока нет рекомендаций', style: text.bodySmall)
          else if (data.optimal)
            Text('Минимальное число переводов', style: text.bodySmall),
          for (final transfer in data.transfers)
            _TransferCard(
              transfer: transfer,
              canPay: transfer.fromUserId == currentUserId,
              onPay: onPay == null ? null : () => onPay!(transfer),
            ),
        ],
      ],
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({required this.balance});

  final ParticipantBalance balance;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (status, sign) = switch (balance.amountKopecks) {
      > 0 => ('Участнику должны', '+'),
      < 0 => ('Участник должен', '−'),
      _ => ('Рассчитался', ''),
    };
    return Row(
      spacing: 12,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Text(balance.name, style: text.labelLarge),
              Text(status, style: text.bodySmall),
            ],
          ),
        ),
        Flexible(
          child: Text(
            '$sign${_rubles(balance.amountKopecks.abs())}',
            style: text.labelLarge,
            textAlign: TextAlign.end,
          ),
        ),
      ],
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({
    required this.transfer,
    required this.canPay,
    required this.onPay,
  });

  final SuggestedTransfer transfer;
  final bool canPay;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return TripSurface(
      radius: fieldRadius,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 12,
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: Color(0xFFEBEDF0),
                    borderRadius: BorderRadius.all(Radius.circular(12)),
                  ),
                  child: Text(
                    transfer.fromName.characters
                        .take(1)
                        .toString()
                        .toUpperCase(),
                    style: text.labelMedium,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  '${transfer.fromName} → ${transfer.toName} · '
                  '${_rubles(transfer.amountKopecks)}',
                  style: text.labelLarge,
                ),
              ),
            ],
          ),
          if (canPay)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonal(
                style: secondaryButtonStyle,
                onPressed: onPay,
                child: const Text('Отметить погашение'),
              ),
            ),
        ],
      ),
    );
  }
}

String _rubles(int kopecks) => '${formatRubleAmount(kopecks)} ₽';
