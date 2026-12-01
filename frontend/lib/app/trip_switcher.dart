import 'package:flutter/material.dart';

import '../features/trips/domain/trip.dart';
import '../features/trips/presentation/trip_catalog.dart';
import '../features/trips/presentation/trip_widgets.dart';
import 'app_theme.dart';

class TripSelector extends StatelessWidget {
  const TripSelector({super.key, required this.trip, required this.onPressed});

  final Trip trip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Выбрать поездку',
    value: trip.details.name,
    excludeSemantics: true,
    onTap: onPressed,
    child: TextButton(
      key: const Key('trip-selector'),
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: tripBlueSurface,
        foregroundColor: tripBlueText,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 13),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 108),
            child: Text(
              trip.details.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 14),
        ],
      ),
    ),
  );
}

Future<void> showTripSwitcher(
  BuildContext context, {
  required TripCatalog catalog,
  required VoidCallback onOpenTrips,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: Colors.white,
  barrierColor: const Color(0xE61A273B),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (context) => SafeArea(
    top: false,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Выбрать поездку',
                  style: Theme.of(context).textTheme.headlineSmall
                      ?.copyWith(fontSize: 22),
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Закрыть',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Flexible(
            child: ListenableBuilder(
              listenable: catalog,
              builder: (context, _) => ListView(
                shrinkWrap: true,
                children: [
                  for (final trip in catalog.trips)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: const Color(0xFFF2F5F9),
                        borderRadius: fieldRadius,
                        child: ListTile(
                          shape: const RoundedRectangleBorder(
                            borderRadius: fieldRadius,
                          ),
                          title: Text(trip.details.name),
                          subtitle: Text(
                            '${tripDateRange(context, trip.details)} · ${tripStatus(trip.details)}',
                          ),
                          selected: catalog.selected?.id == trip.id,
                          selectedColor: const Color(0xFF22623E),
                          trailing: catalog.selected?.id == trip.id
                              ? const CircleAvatar(
                                  radius: 15,
                                  backgroundColor: Color(0xFFEAF6EE),
                                  child: Icon(
                                    Icons.check,
                                    size: 17,
                                    color: Color(0xFF22623E),
                                  ),
                                )
                              : null,
                          onTap: () {
                            catalog.select(trip);
                            Navigator.of(context).pop();
                          },
                        ),
                      ),
                    ),
                  if (catalog.loadingMore)
                    const Center(child: CircularProgressIndicator())
                  else if (catalog.moreFailed)
                    TripLoadError(
                      message: 'Не удалось загрузить следующие поездки',
                      onRetry: catalog.loadMore,
                    )
                  else if (catalog.hasMore &&
                      !catalog.failed &&
                      !catalog.loading)
                    TextButton(
                      onPressed: catalog.loadMore,
                      child: const Text('Загрузить ещё'),
                    ),
                ],
              ),
            ),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              onOpenTrips();
            },
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 48),
              alignment: Alignment.centerLeft,
              backgroundColor: tripBlueSurface,
              foregroundColor: tripBlueText,
            ),
            child: const Text('Все поездки ›'),
          ),
        ],
      ),
    ),
  ),
);
