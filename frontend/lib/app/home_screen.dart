import 'package:flutter/material.dart';

import '../features/notifications/domain/notifications_repository.dart';
import '../features/notifications/domain/trip_notification.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/trips/domain/trip.dart';
import '../features/trips/presentation/trip_catalog.dart';
import '../features/trips/presentation/trip_widgets.dart';
import 'app_theme.dart';
import 'main_tab.dart';
import 'trip_search_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.catalog,
    required this.userName,
    required this.notifications,
    required this.onOpenNotifications,
    required this.onSignOut,
    required this.onOpenTrip,
    required this.onOpenTrips,
    required this.onJoinByCode,
  });

  final TripCatalog catalog;
  final String userName;
  final NotificationsRepository notifications;
  final Future<void> Function() onOpenNotifications;
  final VoidCallback onSignOut;
  final ValueChanged<Trip> onOpenTrip;
  final VoidCallback onOpenTrips;
  final VoidCallback onJoinByCode;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<List<TripNotification>>? _updates;

  Future<List<TripNotification>> _loadUpdates() async {
    try {
      return await widget.notifications.listNotifications(limit: 20, offset: 0);
    } catch (_) {
      // A failed preview should leave the trip overview available.
      return [];
    }
  }

  Future<void> _openNotifications() async {
    await widget.onOpenNotifications();
    if (mounted && _updates != null) setState(() => _updates = _loadUpdates());
  }

  void _openSearch() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => TripSearchScreen(
        catalog: widget.catalog,
        onOpenTrip: widget.onOpenTrip,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    final text = Theme.of(context).textTheme;
    final name = widget.userName.trim();
    final showEmpty =
        catalog.trips.isEmpty && !catalog.loading && !catalog.failed;
    final createTrip = _HomeTripAction(
      icon: const NavigationImage('add_trip', size: 27),
      label: catalog.hasPendingCreation
          ? 'Продолжить создание'
          : 'Создать поездку',
      onTap: () => catalog.openCreate(context),
    );
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () {
          if (_updates != null) setState(() => _updates = _loadUpdates());
          return catalog.refresh();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
          children: [
            Semantics(
              button: true,
              child: Material(
                color: const Color(0xFFF1F1F1),
                borderRadius: BorderRadius.circular(19),
                child: InkWell(
                  borderRadius: BorderRadius.circular(19),
                  onTap: _openSearch,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    child: Row(
                      spacing: 9,
                      children: [
                        NavigationImage('search', size: 22),
                        Text(
                          'Поиск',
                          style: TextStyle(color: Color(0xFF686F79)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 16,
              children: [
                Flexible(
                  child: PopupMenuButton<String>(
                    tooltip: 'Аккаунт',
                    onSelected: (_) => widget.onSignOut(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'sign-out',
                        child: Text('Выйти из аккаунта'),
                      ),
                    ],
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 14,
                      children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: const Color(0xFFC4C7CB),
                          foregroundColor: Colors.white,
                          child: Text(
                            name.characters.take(1).toString().toUpperCase(),
                          ),
                        ),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: text.displaySmall,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                'Т-Путешествия',
                                style: text.bodySmall?.copyWith(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right,
                          color: Color(0xFF687381),
                          size: 18,
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Уведомления',
                  onPressed: _openNotifications,
                  icon: const NavigationImage('notifications', size: 37),
                ),
              ],
            ),
            const SizedBox(height: 11),
            if (catalog.trips.isNotEmpty) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text('Мои поездки', style: _sectionStyle(context)),
                  ),
                  TextButton(
                    onPressed: widget.onOpenTrips,
                    style: TextButton.styleFrom(foregroundColor: tripBlueText),
                    child: const Text(
                      'Все поездки ›',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
              if (catalog.trips.length == 1)
                _OverviewCard(
                  key: ValueKey((
                    catalog.trips.single.id,
                    catalog.coverRevision,
                  )),
                  catalog: catalog,
                  trip: catalog.trips.single,
                  onOpenTrip: widget.onOpenTrip,
                  coverHeight: 105,
                )
              else
                _TripCarousel(catalog: catalog, onOpenTrip: widget.onOpenTrip),
              const SizedBox(height: 18),
            ],
            if (showEmpty)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 16,
                children: [
                  Expanded(child: createTrip),
                  Expanded(
                    child: _HomeTripAction(
                      icon: const Icon(
                        Icons.tag,
                        color: tripBlueText,
                        size: 24,
                      ),
                      label: 'Вступить по коду',
                      onTap: widget.onJoinByCode,
                    ),
                  ),
                ],
              )
            else
              createTrip,
            if (catalog.hasPendingCreation)
              TextButton(
                onPressed: () => catalog.openCreate(context, startOver: true),
                child: const Text('Начать заново'),
              ),
            const SizedBox(height: 24),
            if (catalog.failed)
              TripLoadError(
                message: 'Не удалось загрузить поездки',
                onRetry: catalog.refresh,
              )
            else if (catalog.trips.isEmpty)
              catalog.loading
                  ? const Center(child: CircularProgressIndicator())
                  : const _EmptyHome(),
            if (catalog.trips.isNotEmpty) ...[
              ..._upcoming(catalog.trips),
              _recentUpdate(catalog.selected),
            ],
          ],
        ),
      ),
    );
  }

  Iterable<Widget> _upcoming(List<Trip> trips) sync* {
    final today = DateUtils.dateOnly(DateTime.now());
    final upcoming =
        trips.where((trip) => !trip.details.startDate.isBefore(today)).toList()
          ..sort(
            (first, second) =>
                first.details.startDate.compareTo(second.details.startDate),
          );
    if (upcoming.isEmpty) return;

    yield Text('Ближайшее', style: _sectionStyle(context));
    for (final trip in upcoming.take(2)) {
      yield Padding(
        padding: const EdgeInsets.only(top: 9),
        child: _OverviewRow(
          asset: 'upcoming',
          title: 'Начало поездки',
          subtitle:
              '${MaterialLocalizations.of(context).formatShortMonthDay(trip.details.startDate)} · ${trip.details.name}',
          onTap: () => widget.onOpenTrip(trip),
        ),
      );
    }
    yield const SizedBox(height: 18);
  }

  Widget _recentUpdate(Trip? trip) => FutureBuilder<List<TripNotification>>(
    future: _updates ??= _loadUpdates(),
    builder: (context, snapshot) {
      final update = snapshot.data
          ?.where((item) => item.tripId == trip?.id)
          .firstOrNull;
      if (update == null) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Text('Последние обновления', style: _sectionStyle(context)),
          _OverviewRow(
            asset: 'recent',
            title: notificationEventLabel(update.eventType),
            subtitle:
                '${trip!.details.name} · ${MaterialLocalizations.of(context).formatShortDate(update.createdAt.toLocal())}',
            onTap: _openNotifications,
          ),
        ],
      );
    },
  );
}

TextStyle? _sectionStyle(BuildContext context) =>
    Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 19);

class _HomeTripAction extends StatelessWidget {
  const _HomeTripAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final Widget icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: buttonRadius,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          DecoratedBox(
            decoration: const BoxDecoration(
              color: Color(0xFFF3F5F5),
              borderRadius: BorderRadius.all(Radius.circular(21)),
            ),
            child: SizedBox(height: 40, child: Center(child: icon)),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(fontWeight: FontWeight.w400),
          ),
        ],
      ),
    ),
  );
}

class _EmptyHome extends StatelessWidget {
  const _EmptyHome();

  @override
  Widget build(BuildContext context) => TripSurface(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        const Center(child: NavigationImage('empty_trips', size: 48)),
        Text(
          'Пока нет поездок',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontSize: 22),
        ),
        Text(
          'Создайте поездку или присоединитесь к друзьям по коду.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _TripCarousel extends StatefulWidget {
  const _TripCarousel({required this.catalog, required this.onOpenTrip});

  final TripCatalog catalog;
  final ValueChanged<Trip> onOpenTrip;

  @override
  State<_TripCarousel> createState() => _TripCarouselState();
}

class _TripCarouselState extends State<_TripCarousel> {
  int get _selectedIndex => widget.catalog.trips
      .indexWhere((trip) => trip.id == widget.catalog.selected?.id)
      .clamp(0, widget.catalog.trips.length - 1);

  late final _controller = PageController(
    initialPage: _selectedIndex,
    viewportFraction: 0.68,
  );

  late int _visibleIndex = _controller.initialPage;

  @override
  void didUpdateWidget(covariant _TripCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = _selectedIndex;
    if (_visibleIndex == selected) return;
    _visibleIndex = selected;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && selected == _selectedIndex && _controller.hasClients) {
        _controller.jumpToPage(selected);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    return Column(
      spacing: 6,
      children: [
        SizedBox(
          height: 125 + MediaQuery.textScalerOf(context).scale(33),
          child: PageView.builder(
            controller: _controller,
            padEnds: false,
            clipBehavior: Clip.none,
            itemCount: catalog.trips.length,
            onPageChanged: (index) {
              _visibleIndex = index;
              catalog.select(catalog.trips[index]);
            },
            itemBuilder: (context, index) {
              final trip = catalog.trips[index];
              return Padding(
                padding: const EdgeInsets.only(right: 14, bottom: 8),
                child: _OverviewCard(
                  key: ValueKey((trip.id, catalog.coverRevision)),
                  catalog: catalog,
                  trip: trip,
                  onOpenTrip: widget.onOpenTrip,
                  coverHeight: 88,
                ),
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: 8,
          children: [
            for (
              var index = 0;
              index < catalog.trips.length && index < 5;
              index++
            )
              Container(
                height: 5,
                width: index == _selectedIndex.clamp(0, 4) ? 15 : 6,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: index == _selectedIndex.clamp(0, 4)
                      ? const Color(0xFF4188F9)
                      : const Color(0xFFD4DAE2),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({
    super.key,
    required this.catalog,
    required this.trip,
    required this.onOpenTrip,
    required this.coverHeight,
  });

  final TripCatalog catalog;
  final Trip trip;
  final ValueChanged<Trip> onOpenTrip;
  final double coverHeight;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final status = tripStatus(trip.details);
    final active = status == 'В поездке';
    return TripSurface(
      onTap: () => onOpenTrip(trip),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              if (trip.hasCover)
                TripCoverImage(
                  repository: catalog.repository,
                  tripId: trip.id,
                  height: coverHeight,
                )
              else
                ColoredBox(
                  color: tripBlueSurface,
                  child: SizedBox(
                    width: double.infinity,
                    height: coverHeight,
                    child: const Center(
                      child: NavigationImage('empty_trips', size: 48),
                    ),
                  ),
                ),
              Positioned(
                left: 8,
                top: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: active ? const Color(0xFFEAF6EE) : Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    child: Text(
                      '● $status',
                      style: text.labelMedium?.copyWith(
                        fontSize: 10,
                        color: active ? const Color(0xFF22623E) : tripBlueText,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  trip.details.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelLarge,
                ),
                Text(
                  tripDateRange(context, trip.details),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OverviewRow extends StatelessWidget {
  const _OverviewRow({
    required this.asset,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String asset;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TripSurface(
    radius: fieldRadius,
    onTap: onTap,
    padding: const EdgeInsets.all(10),
    child: Row(
      spacing: 10,
      children: [
        NavigationImage(asset, size: 36),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(title, style: Theme.of(context).textTheme.labelLarge),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        const Icon(Icons.chevron_right, size: 16, color: Color(0xFF687381)),
      ],
    ),
  );
}
