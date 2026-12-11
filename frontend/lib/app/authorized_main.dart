import 'dart:async';

import 'package:flutter/material.dart';

import '../features/auth/domain/auth_models.dart';
import '../features/expenses/data/http_expenses_repository.dart';
import '../features/expenses/presentation/expenses_screen.dart';
import '../features/invitations/data/invitations_repository.dart';
import '../features/invitations/presentation/join_by_code_screen.dart';
import '../features/notifications/data/http_notifications_repository.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/settlements/data/http_settlements_repository.dart';
import '../features/settlements/presentation/settlement_history_screen.dart';
import '../features/settlements/presentation/settlements_screen.dart';
import '../features/trip_management/data/http_trip_management_repository.dart';
import '../features/trip_members/presentation/trip_members_screen.dart';
import '../features/trips/data/http_trips_repository.dart';
import '../features/trips/domain/trip.dart';
import '../features/trips/domain/trip_finance_drafts.dart';
import '../features/trips/presentation/trip_catalog.dart';
import '../features/trips/presentation/trip_details_screen.dart';
import '../features/trips/presentation/trip_widgets.dart';
import '../features/trips/presentation/trips_screen.dart';
import 'api_scope.dart';
import 'home_screen.dart';
import 'main_tab.dart';
import 'trip_switcher.dart';

class AuthorizedMain extends StatefulWidget {
  const AuthorizedMain({
    super.key,
    required this.user,
    required this.onSignOut,
  });

  final AuthUser user;
  final VoidCallback onSignOut;

  @override
  State<AuthorizedMain> createState() => _AuthorizedMainState();
}

class _AuthorizedMainState extends State<AuthorizedMain> {
  final _financeDrafts = <String, TripFinanceDrafts>{};
  TripCatalog? _catalog;
  late InvitationsRepository _invitations;
  late HttpNotificationsRepository _notifications;
  MainTab _tab = MainTab.home;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final api = ApiScope.of(context);
    if (_catalog != null) return;
    _catalog = TripCatalog(HttpTripsRepository(api.client, api.baseUri))
      ..refresh();
    _invitations = InvitationsRepository(api.client, api.baseUri);
    _notifications = HttpNotificationsRepository(api.client, api.baseUri);
  }

  @override
  void dispose() {
    _catalog?.dispose();
    super.dispose();
  }

  void _openTab(MainTab tab) => setState(() => _tab = tab);

  TripFinanceDrafts _draftsFor(String tripId) =>
      _financeDrafts.putIfAbsent(tripId, TripFinanceDrafts.new);

  Future<void> _openTrip(Trip trip) async {
    final catalog = _catalog!;
    final api = ApiScope.of(context);
    catalog.select(trip);
    final result = await Navigator.of(context).push<TripMembersResult>(
      MaterialPageRoute(
        builder: (_) => TripDetailsScreen(
          repository: catalog.repository,
          tripId: trip.id,
          currentUserId: widget.user.id,
          financeDrafts: _draftsFor(trip.id),
          invitations: _invitations,
          management: HttpTripManagementRepository(
            api.client,
            api.baseUri,
            trip.id,
          ),
          onTripChanged: catalog.applyTripUpdate,
        ),
      ),
    );
    if (!mounted || result != TripMembersResult.left) return;
    _financeDrafts.remove(trip.id);
    await catalog.removeAndRefresh(trip.id);
  }

  Future<void> _openJoinByCode() {
    late final MaterialPageRoute<void> route;
    route = MaterialPageRoute(
      builder: (_) =>
          JoinByCodeScreen(onJoin: (code) => _joinByCode(code, route)),
    );
    return Navigator.of(context).push(route);
  }

  Future<void> _joinByCode(String code, Route<void> route) async {
    final trip = await _invitations.join(code);
    if (!mounted) return;
    final catalog = _catalog!;
    unawaited(
      route.isCurrent ? catalog.selectAndRefresh(trip) : catalog.refresh(),
    );
  }

  Future<void> _openNotifications() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => NotificationsScreen(
        repository: _notifications,
        tripNames: {
          for (final trip in _catalog!.trips) trip.id: trip.details.name,
        },
        userNames: {widget.user.id: widget.user.name},
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog!;
    return PopScope(
      canPop: _tab == MainTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _openTab(MainTab.home);
      },
      child: Scaffold(
        body: ListenableBuilder(
          listenable: catalog,
          builder: (context, _) => switch (_tab) {
            MainTab.home => HomeScreen(
              catalog: catalog,
              userName: widget.user.name,
              notifications: _notifications,
              onOpenNotifications: _openNotifications,
              onSignOut: widget.onSignOut,
              onOpenTrip: _openTrip,
              onJoinByCode: _openJoinByCode,
              onOpenTrips: () => _openTab(MainTab.trips),
            ),
            MainTab.trips => TripsScreen(
              repository: catalog.repository,
              catalog: catalog,
              currentUserId: widget.user.id,
              onSignOut: widget.onSignOut,
              onNotifications: _openNotifications,
              onOpenTrip: _openTrip,
              onJoinByCode: _openJoinByCode,
            ),
            _ => _buildTripSection(catalog),
          },
        ),
        bottomNavigationBar: MainNavigation(tab: _tab, onSelect: _openTab),
      ),
    );
  }

  Widget _buildTripSection(TripCatalog catalog) {
    final trip = catalog.selected;
    final header = AppBar(
      automaticallyImplyLeading: false,
      backgroundColor: Colors.white,
      scrolledUnderElevation: 0,
      title: Text(
        _tab.title,
        maxLines: 2,
        style: Theme.of(context).textTheme.headlineSmall
            ?.copyWith(height: 1.05),
      ),
      actions: [
        if (trip != null)
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: TripSelector(
              trip: trip,
              onPressed: () => showTripSwitcher(
                context,
                catalog: catalog,
                onOpenTrips: () => _openTab(MainTab.trips),
              ),
            ),
          ),
      ],
    );
    if (trip == null) {
      return Scaffold(
        appBar: header,
        body: SafeArea(
          top: false,
          child: catalog.loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (catalog.failed)
                      TripLoadError(
                        message: 'Не удалось загрузить поездки',
                        onRetry: catalog.refresh,
                      )
                    else
                      TripSurface(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 10,
                          children: [
                            Text(
                              'Пока нет поездок',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const Text(
                              'Создайте поездку, чтобы открыть раздел.',
                            ),
                            FilledButton(
                              onPressed: () => catalog.openCreate(context),
                              child: const Text('Создать поездку'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      );
    }

    final api = ApiScope.of(context);
    // Trip changes replace the screen and pending reads. The session owns drafts.
    final key = ValueKey(trip.id);
    return switch (_tab) {
      MainTab.expenses => ExpensesScreen(
        key: key,
        repository: HttpExpensesRepository(api.client, api.baseUri, trip.id),
        tripId: trip.id,
        tripName: trip.details.name,
        currentUserId: widget.user.id,
        isOrganizer: trip.role == 'owner',
        appBar: header,
        drafts: _draftsFor(trip.id).expenses,
      ),
      MainTab.debts => SettlementsScreen(
        key: key,
        repository: HttpSettlementsRepository(api.client, api.baseUri, trip.id),
        tripName: trip.details.name,
        currentUserId: widget.user.id,
        appBar: header,
        showHistory: false,
        drafts: _draftsFor(trip.id).settlements,
      ),
      MainTab.history => SettlementHistoryScreen(
        key: key,
        repository: HttpSettlementsRepository(api.client, api.baseUri, trip.id),
        appBar: header,
      ),
      _ => throw StateError('No trip section for $_tab'),
    };
  }
}
