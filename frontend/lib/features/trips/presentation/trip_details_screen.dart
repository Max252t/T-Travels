import 'package:flutter/material.dart';

import '../../../app/api_scope.dart';
import '../../../app/app_theme.dart';
import '../../expenses/data/http_expenses_repository.dart';
import '../../expenses/presentation/expenses_screen.dart';
import '../../invitations/data/invitations_repository.dart';
import '../../invitations/presentation/invite_by_code_screen.dart';
import '../../settlements/data/http_settlements_repository.dart';
import '../../settlements/presentation/settlements_screen.dart';
import '../domain/trip.dart';
import '../domain/trip_finance_drafts.dart';
import '../domain/trips_repository.dart';
import 'trip_widgets.dart';

class TripDetailsScreen extends StatefulWidget {
  const TripDetailsScreen({
    super.key,
    required this.repository,
    required this.tripId,
    this.invitations,
    this.currentUserId,
    this.financeDrafts,
  });

  final TripsRepository repository;
  final String tripId;
  final InvitationsRepository? invitations;
  final String? currentUserId;
  final TripFinanceDrafts? financeDrafts;

  @override
  State<TripDetailsScreen> createState() => _TripDetailsScreenState();
}

class _TripDetailsScreenState extends State<TripDetailsScreen> {
  late Future<Trip> _trip = widget.repository.getTrip(widget.tripId);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const TripAppBar('О поездке'),
    body: SafeArea(
      top: false,
      child: FutureBuilder<Trip>(
        future: _trip,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (snapshot.hasData)
                _TripDetails(
                  trip: snapshot.requireData,
                  repository: widget.repository,
                  invitations: widget.invitations,
                  currentUserId: widget.currentUserId,
                  financeDrafts: widget.financeDrafts,
                )
              else
                TripLoadError(
                  message: 'Не удалось загрузить карточку поездки',
                  onRetry: () => setState(
                    () => _trip = widget.repository.getTrip(widget.tripId),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

class _TripDetails extends StatelessWidget {
  const _TripDetails({
    required this.trip,
    required this.repository,
    required this.invitations,
    required this.currentUserId,
    required this.financeDrafts,
  });

  final Trip trip;
  final TripsRepository repository;
  final InvitationsRepository? invitations;
  final String? currentUserId;
  final TripFinanceDrafts? financeDrafts;

  @override
  Widget build(BuildContext context) {
    final details = trip.details;
    final text = Theme.of(context).textTheme;
    final dates = MaterialLocalizations.of(context);
    final start = dates.formatCompactDate(details.startDate);
    final end = dates.formatCompactDate(details.endDate);
    final period = start == end ? start : '$start – $end';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        TripSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (trip.hasCover)
                TripCoverImage(
                  repository: repository,
                  tripId: trip.id,
                  height: 115,
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 12, 15, 13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      details.name,
                      style: text.headlineSmall?.copyWith(fontSize: 22),
                    ),
                    Text(details.destination, style: text.bodyMedium),
                    Text(
                      '$period · ${tripStatus(details)}',
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        TripSurface(
          padding: const EdgeInsets.all(18),
          child: Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text('Бюджет поездки', style: text.labelMedium),
                    Text(tripBudget(trip), style: text.displaySmall),
                  ],
                ),
              ),
              const Image(
                image: AssetImage('assets/trips/budget.png'),
                width: 42,
                height: 42,
                excludeFromSemantics: true,
              ),
            ],
          ),
        ),
        FilledButton.tonalIcon(
          style: secondaryButtonStyle,
          onPressed: () {
            final api = ApiScope.of(context);
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => ExpensesScreen(
                  repository: HttpExpensesRepository(
                    api.client,
                    api.baseUri,
                    trip.id,
                  ),
                  tripId: trip.id,
                  tripName: details.name,
                  isOrganizer: trip.role == 'owner',
                  currentUserId: currentUserId,
                  drafts: financeDrafts?.expenses,
                ),
              ),
            );
          },
          icon: const Icon(Icons.receipt_long_outlined),
          label: const Text('Расходы'),
        ),
        FilledButton.tonalIcon(
          style: secondaryButtonStyle,
          onPressed: () {
            final api = ApiScope.of(context);
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => SettlementsScreen(
                  repository: HttpSettlementsRepository(
                    api.client,
                    api.baseUri,
                    trip.id,
                  ),
                  tripName: details.name,
                  currentUserId: currentUserId,
                  drafts: financeDrafts?.settlements,
                ),
              ),
            );
          },
          icon: const Icon(Icons.swap_horiz),
          label: const Text('Взаиморасчёты'),
        ),
        DecoratedBox(
          decoration: const BoxDecoration(
            color: Color(0xFFF5F7F6),
            borderRadius: fieldRadius,
          ),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 5,
              children: [
                Text('Ваша роль', style: text.labelMedium),
                Text(
                  trip.role == 'owner' ? 'Организатор' : 'Участник',
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        ),
        if (invitations case final repository? when trip.role == 'owner')
          FilledButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) =>
                    InviteByCodeScreen(repository: repository, tripId: trip.id),
              ),
            ),
            child: const Text('Пригласить по коду'),
          ),
      ],
    );
  }
}
