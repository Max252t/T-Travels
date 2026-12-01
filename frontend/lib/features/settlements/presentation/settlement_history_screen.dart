import 'package:flutter/material.dart';

import '../../trips/presentation/trip_widgets.dart';
import '../domain/settlements_repository.dart';
import 'settlement_history.dart';

class SettlementHistoryScreen extends StatefulWidget {
  const SettlementHistoryScreen({
    super.key,
    required this.repository,
    required this.appBar,
  });

  final SettlementsRepository repository;
  final PreferredSizeWidget appBar;

  @override
  State<SettlementHistoryScreen> createState() =>
      _SettlementHistoryScreenState();
}

class _SettlementHistoryScreenState extends State<SettlementHistoryScreen> {
  late Future<SettlementSnapshot> _snapshot = loadSettlementSnapshot(
    widget.repository,
  );

  Future<void> _reload() async {
    final load = loadSettlementSnapshot(widget.repository);
    setState(() => _snapshot = load);
    try {
      await load;
    } catch (_) {
      // The FutureBuilder shows the error and retry action.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: widget.appBar,
    body: SafeArea(
      top: false,
      child: FutureBuilder<SettlementSnapshot>(
        future: _snapshot,
        builder: (context, snapshot) {
          final loaded = snapshot.connectionState == ConnectionState.done;
          if (!loaded) return const Center(child: CircularProgressIndicator());
          final data = snapshot.data;
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (data == null)
                  TripLoadError(
                    message: 'Не удалось загрузить историю погашений',
                    onRetry: _reload,
                  )
                else
                  SettlementHistory(
                    key: ObjectKey(data.overview),
                    repository: widget.repository,
                    firstPage: data.history!,
                    names: {
                      for (final balance in data.overview.balances)
                        balance.userId: balance.name,
                    },
                    enabled: true,
                    showTitle: false,
                    onSnapshotChanged: _reload,
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
