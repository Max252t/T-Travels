import 'package:flutter/material.dart';

import '../../../core/ruble_amount.dart';
import '../../trips/presentation/trip_widgets.dart';
import '../domain/trip_management_repository.dart';

class TripBudgetScreen extends StatelessWidget {
  const TripBudgetScreen({super.key, required this.repository});

  final TripManagementRepository repository;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const TripAppBar('Аналитика бюджета'),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [TripBudgetCard(repository: repository, analytics: true)],
      ),
    ),
  );
}

class TripBudgetCard extends StatefulWidget {
  const TripBudgetCard({
    super.key,
    required this.repository,
    this.analytics = false,
    this.onTap,
  });

  final TripManagementRepository repository;
  final bool analytics;
  final VoidCallback? onTap;

  @override
  State<TripBudgetCard> createState() => _TripBudgetCardState();
}

class _TripBudgetCardState extends State<TripBudgetCard> {
  late Future<TripBudget> _budget = widget.repository.loadBudget();

  @override
  Widget build(BuildContext context) => FutureBuilder<TripBudget>(
    future: _budget,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return TripLoadError(
          message: 'Не удалось загрузить бюджет',
          onRetry: () =>
              setState(() => _budget = widget.repository.loadBudget()),
        );
      }
      final budget = snapshot.data;
      if (budget == null) {
        return const TripSurface(
          padding: EdgeInsets.all(18),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      final text = Theme.of(context).textTheme;
      final progress = budget.budgetKopecks == 0
          ? null
          : budget.spentKopecks / budget.budgetKopecks;
      final spent = _money(budget.spentKopecks, budget.currency);
      final limit = _money(budget.budgetKopecks, budget.currency);
      final remaining = _money(budget.remainingKopecks, budget.currency);
      return TripSurface(
        onTap: widget.onTap,
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 6,
                    children: [
                      Text(
                        widget.analytics && progress != null
                            ? 'ПОТРАЧЕНО ${(progress * 100).round()}%'
                            : 'Потрачено из бюджета',
                        style: text.labelMedium,
                      ),
                      Text(spent, style: text.displaySmall),
                    ],
                  ),
                ),
                if (!widget.analytics)
                  const Image(
                    image: AssetImage('assets/trips/budget.png'),
                    width: 42,
                    height: 42,
                    excludeFromSemantics: true,
                  ),
              ],
            ),
            Text(
              widget.analytics
                  ? 'Лимит $limit · Осталось $remaining'
                  : 'из $limit · Осталось $remaining',
              style: text.bodySmall,
            ),
            if (progress != null)
              LinearProgressIndicator(
                value: progress.clamp(0, 1).toDouble(),
                borderRadius: BorderRadius.circular(4),
                minHeight: 5,
              ),
          ],
        ),
      );
    },
  );

  String _money(int kopecks, String currency) {
    final sign = kopecks < 0 ? '−' : '';
    final unit = currency == 'RUB' ? '₽' : currency;
    return '$sign${formatRubleAmount(kopecks.abs())}\u00a0$unit';
  }
}
