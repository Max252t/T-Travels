import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/settlements_repository.dart';
import '../domain/trip_settlements.dart';

class SettlementsScreen extends StatefulWidget {
  const SettlementsScreen({
    super.key,
    required this.repository,
    required this.tripName,
  });

  final SettlementsRepository repository;
  final String tripName;

  @override
  State<SettlementsScreen> createState() => _SettlementsScreenState();
}

class _SettlementsScreenState extends State<SettlementsScreen> {
  late Future<TripSettlements> _settlements = widget.repository.load();

  Future<void> _reload() async {
    final load = widget.repository.load();
    setState(() {
      _settlements = load;
    });
    try {
      await load;
    } catch (_) {
      // FutureBuilder displays the error. End the refresh indicator as well.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: TripAppBar('Взаиморасчёты', subtitle: widget.tripName),
    body: SafeArea(
      top: false,
      child: FutureBuilder<TripSettlements>(
        future: _settlements,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null &&
              snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (data == null)
                  TripLoadError(
                    message: 'Не удалось загрузить взаиморасчёты',
                    onRetry: _reload,
                  )
                else
                  _SettlementContent(data: data),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _SettlementContent extends StatelessWidget {
  const _SettlementContent({required this.data});

  final TripSettlements data;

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
            _TransferCard(transfer: transfer),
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
  const _TransferCard({required this.transfer});

  final SuggestedTransfer transfer;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return TripSurface(
      radius: fieldRadius,
      padding: const EdgeInsets.all(14),
      child: Row(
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
                transfer.fromName.characters.take(1).toString().toUpperCase(),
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
    );
  }
}

String _rubles(int kopecks) => '${formatRubleAmount(kopecks)} ₽';
