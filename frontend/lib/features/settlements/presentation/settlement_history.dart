import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/settlement_payment.dart';
import '../domain/settlements_repository.dart';

const settlementHistoryPageSize = 20;

class SettlementHistory extends StatefulWidget {
  const SettlementHistory({
    super.key,
    required this.repository,
    required this.firstPage,
    required this.names,
    required this.enabled,
    required this.onSnapshotChanged,
  });

  final SettlementsRepository repository;
  final SettlementHistoryPage firstPage;
  final Map<String, String> names;
  final bool enabled;
  final Future<void> Function() onSnapshotChanged;

  @override
  State<SettlementHistory> createState() => _SettlementHistoryState();
}

class _SettlementHistoryState extends State<SettlementHistory> {
  late List<SettlementHistoryEntry> _entries = widget.firstPage.entries;
  late bool _hasMore = _entries.length == settlementHistoryPageSize;
  bool _loadingMore = false;
  bool _failed = false;

  Future<void> _loadMore() async {
    if (_loadingMore || !widget.enabled) return;
    setState(() {
      _loadingMore = true;
      _failed = false;
    });
    try {
      final page = await widget.repository.listHistory(
        limit: settlementHistoryPageSize,
        offset: _entries.length,
        snapshotRevision: widget.firstPage.snapshotRevision,
      );
      if (!mounted) return;
      setState(() {
        _entries = [..._entries, ...page.entries];
        _hasMore = page.entries.length == settlementHistoryPageSize;
        _loadingMore = false;
      });
    } on SettlementHistorySnapshotChanged {
      if (mounted && widget.enabled) await widget.onSnapshotChanged();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loadingMore = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final dates = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        Text('История погашений', style: text.titleMedium),
        if (_entries.isEmpty) Text('Погашений пока нет', style: text.bodySmall),
        for (final entry in _entries)
          TripSurface(
            key: ValueKey(entry.id),
            radius: fieldRadius,
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 3,
              children: [
                Text(
                  '${widget.names[entry.fromUserId] ?? 'Участник'} → '
                  '${widget.names[entry.toUserId] ?? 'Участник'} · '
                  '${formatRubleAmount(entry.amountKopecks)} ₽',
                  style: text.labelLarge,
                ),
                Text(
                  dates.formatCompactDate(entry.createdAt.toLocal()),
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        if (_loadingMore)
          const Center(child: CircularProgressIndicator())
        else if (_failed && widget.enabled)
          TripLoadError(
            message: 'Не удалось загрузить следующие погашения',
            onRetry: _loadMore,
          )
        else if (_hasMore)
          FilledButton.tonal(
            style: secondaryButtonStyle,
            onPressed: widget.enabled ? _loadMore : null,
            child: const Text('Загрузить ещё переводы'),
          ),
      ],
    );
  }
}
