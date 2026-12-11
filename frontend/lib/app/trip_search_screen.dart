import 'package:flutter/material.dart';

import '../features/trips/domain/trip.dart';
import '../features/trips/presentation/trip_catalog.dart';
import '../features/trips/presentation/trip_widgets.dart';
import 'app_theme.dart';

class TripSearchScreen extends StatefulWidget {
  const TripSearchScreen({
    super.key,
    required this.catalog,
    required this.onOpenTrip,
  });

  final TripCatalog catalog;
  final ValueChanged<Trip> onOpenTrip;

  @override
  State<TripSearchScreen> createState() => _TripSearchScreenState();
}

class _TripSearchScreenState extends State<TripSearchScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const TripAppBar('Поиск поездок'),
    body: ListenableBuilder(
      listenable: widget.catalog,
      builder: (context, _) {
        final catalog = widget.catalog;
        final results = catalog.trips.where((trip) {
          final details = trip.details;
          return details.name.toLowerCase().contains(_query) ||
              details.destination.toLowerCase().contains(_query);
        }).toList();
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              textInputAction: TextInputAction.search,
              onChanged: (value) =>
                  setState(() => _query = value.trim().toLowerCase()),
              decoration: const InputDecoration(
                hintText: 'По названию поездки',
                prefixIcon: Icon(Icons.search),
                filled: true,
                fillColor: Color(0xFFF1F1F1),
                border: OutlineInputBorder(
                  borderRadius: fieldRadius,
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Ваши поездки',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 10),
            for (final trip in results)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TripSurface(
                  onTap: () {
                    FocusScope.of(context).unfocus();
                    widget.onOpenTrip(trip);
                  },
                  child: ListTile(
                    title: Text(trip.details.name),
                    subtitle: Text(
                      '${tripDateRange(context, trip.details)} · ${tripStatus(trip.details)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                  ),
                ),
              ),
            if (catalog.failed || catalog.moreFailed)
              TripLoadError(
                message: 'Не удалось загрузить поездки',
                onRetry: catalog.failed ? catalog.refresh : catalog.loadMore,
              )
            else if (catalog.loading || catalog.loadingMore)
              const Center(child: CircularProgressIndicator())
            else if (catalog.hasMore)
              TextButton(
                onPressed: catalog.loadMore,
                child: const Text('Загрузить ещё'),
              )
            else if (results.isEmpty)
              Text(_query.isEmpty ? 'Пока нет поездок' : 'Поездки не найдены'),
          ],
        );
      },
    ),
  );
}
