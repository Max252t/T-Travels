import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/api_scope.dart';
import '../../../app/app_theme.dart';
import '../../expenses/data/http_expenses_repository.dart';
import '../../expenses/presentation/expenses_screen.dart';
import '../../invitations/data/invitations_repository.dart';
import '../../invitations/presentation/invite_by_code_screen.dart';
import '../../settlements/data/http_settlements_repository.dart';
import '../../settlements/presentation/settlements_screen.dart';
import '../../trip_management/domain/trip_management_repository.dart';
import '../../trip_management/presentation/trip_budget_screen.dart';
import '../../trip_management/presentation/trip_cover_screen.dart';
import '../../trip_members/presentation/open_trip_members.dart';
import '../../trip_members/presentation/trip_members_screen.dart';
import '../domain/trip.dart';
import '../domain/trip_finance_drafts.dart';
import '../domain/trips_repository.dart';
import 'trip_cover_picker.dart';
import 'trip_widgets.dart';

class TripDetailsScreen extends StatefulWidget {
  const TripDetailsScreen({
    super.key,
    required this.repository,
    required this.tripId,
    this.invitations,
    this.currentUserId,
    this.financeDrafts,
    this.management,
    this.onTripChanged,
  });

  final TripsRepository repository;
  final String tripId;
  final InvitationsRepository? invitations;
  final String? currentUserId;
  final TripFinanceDrafts? financeDrafts;
  final TripManagementRepository? management;
  final ValueChanged<Trip>? onTripChanged;

  @override
  State<TripDetailsScreen> createState() => _TripDetailsScreenState();
}

class _TripDetailsScreenState extends State<TripDetailsScreen> {
  late Future<Trip> _trip = widget.repository.getTrip(widget.tripId);
  int _coverRevision = 0;
  int _budgetRevision = 0;
  bool _choosingCover = false;

  void _openBudget() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TripBudgetScreen(repository: widget.management!),
      ),
    );
  }

  Future<void> _changeCover(Trip trip, {required bool remove}) async {
    if (_choosingCover) return;
    _choosingCover = true;
    try {
      TripCover? cover;
      if (!remove) {
        cover = await pickTripCover(ImagePicker());
        if (!mounted || cover == null) return;
      }
      final updated = await Navigator.of(context).push<Trip>(
        MaterialPageRoute(
          builder: (_) => TripCoverScreen(
            repository: widget.management!,
            tripName: trip.details.name,
            cover: cover,
          ),
        ),
      );
      if (!mounted || updated == null) return;
      widget.onTripChanged?.call(updated);
      setState(() {
        _coverRevision++;
        _trip = Future.value(updated);
      });
    } on TripCoverInputError catch (error) {
      _showCoverError(error.message);
    } on Exception {
      _showCoverError('Не удалось открыть фото.');
    } finally {
      _choosingCover = false;
    }
  }

  void _showCoverError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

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
                  management: widget.management,
                  coverRevision: _coverRevision,
                  budgetRevision: _budgetRevision,
                  onOpenBudget: _openBudget,
                  onReplaceCover: () =>
                      _changeCover(snapshot.requireData, remove: false),
                  onRemoveCover: () =>
                      _changeCover(snapshot.requireData, remove: true),
                  onExpensesClosed: () {
                    if (mounted) setState(() => _budgetRevision++);
                  },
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
    required this.management,
    required this.coverRevision,
    required this.budgetRevision,
    required this.onOpenBudget,
    required this.onReplaceCover,
    required this.onRemoveCover,
    required this.onExpensesClosed,
  });

  final Trip trip;
  final TripsRepository repository;
  final InvitationsRepository? invitations;
  final String? currentUserId;
  final TripFinanceDrafts? financeDrafts;
  final TripManagementRepository? management;
  final int coverRevision;
  final int budgetRevision;
  final VoidCallback onOpenBudget;
  final VoidCallback onReplaceCover;
  final VoidCallback onRemoveCover;
  final VoidCallback onExpensesClosed;

  Future<void> _openMembers(BuildContext context, String userId) async {
    final result = await openTripMembers(
      context,
      trip: trip,
      currentUserId: userId,
      financeDrafts: financeDrafts,
      onInvite: invitations == null ? null : _openInvite,
    );
    if (context.mounted && result == TripMembersResult.left) {
      Navigator.pop(context, result);
    }
  }

  Future<void> _openInvite(BuildContext context) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) =>
              InviteByCodeScreen(repository: invitations!, tripId: trip.id),
        ),
      );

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
                  key: ValueKey(coverRevision),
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
        if (management != null && trip.role == 'owner')
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: FilledButton.tonal(
                  style: secondaryButtonStyle,
                  onPressed: onReplaceCover,
                  child: Text(
                    trip.hasCover ? 'Заменить фото' : 'Добавить фото',
                  ),
                ),
              ),
              if (trip.hasCover)
                TextButton(
                  onPressed: onRemoveCover,
                  child: const Text('Удалить фото'),
                ),
            ],
          ),
        if (management case final management?)
          TripBudgetCard(
            key: ValueKey(budgetRevision),
            repository: management,
            onTap: onOpenBudget,
          )
        else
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
        if (currentUserId case final userId?)
          TripSurface(
            padding: const EdgeInsets.all(14),
            onTap: () => _openMembers(context, userId),
            child: Row(
              spacing: 12,
              children: [
                const Icon(Icons.people_outline),
                Expanded(child: Text('Участники', style: text.labelLarge)),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        FilledButton.tonalIcon(
          style: secondaryButtonStyle,
          onPressed: () async {
            final api = ApiScope.of(context);
            await Navigator.of(context).push<void>(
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
            onExpensesClosed();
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
        if (invitations != null && trip.role == 'owner')
          FilledButton(
            onPressed: () => _openInvite(context),
            child: const Text('Пригласить по коду'),
          ),
      ],
    );
  }
}
