import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../app/app_theme.dart';
import '../../../core/ruble_amount.dart';
import '../domain/trip.dart';
import '../domain/trips_repository.dart';

const tripBlueSurface = Color(0xFFEAF3FF);
const tripBlueText = Color(0xFF326CB9);

class TripAppBar extends StatelessWidget implements PreferredSizeWidget {
  const TripAppBar(this.title, {super.key, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Size get preferredSize => Size.fromHeight(subtitle == null ? 77 : 97);

  @override
  Widget build(BuildContext context) => AppBar(
    toolbarHeight: preferredSize.height,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    scrolledUnderElevation: 0,
    leadingWidth: 64,
    leading: const Padding(
      padding: EdgeInsets.only(left: 12),
      child: BackButton(),
    ),
    titleSpacing: 0,
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.headlineSmall),
        if (subtitle case final subtitle?)
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    ),
  );
}

class TripSurface extends StatelessWidget {
  const TripSurface({
    super.key,
    required this.child,
    this.radius = cardRadius,
    this.padding = EdgeInsets.zero,
    this.onTap,
  });

  final Widget child;
  final BorderRadius radius;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(borderRadius: radius, boxShadow: cardShadows),
    child: Material(
      color: Colors.white,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

class TripLoadError extends StatelessWidget {
  const TripLoadError({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => TripSurface(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        FilledButton(onPressed: onRetry, child: const Text('Повторить')),
      ],
    ),
  );
}

class TripCoverImage extends StatefulWidget {
  const TripCoverImage({
    super.key,
    required this.repository,
    required this.tripId,
    required this.height,
  });

  final TripsRepository repository;
  final String tripId;
  final double height;

  @override
  State<TripCoverImage> createState() => _TripCoverImageState();
}

class _TripCoverImageState extends State<TripCoverImage> {
  late final Future<Uint8List> _cover = widget.repository.getCover(
    widget.tripId,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _cover,
    builder: (context, snapshot) {
      final placeholder = SizedBox(
        height: widget.height,
        width: double.infinity,
        child: const ColoredBox(color: tripBlueSurface),
      );
      final bytes = snapshot.data;
      if (bytes == null) return placeholder;
      return Image.memory(
        bytes,
        width: double.infinity,
        height: widget.height,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => placeholder,
      );
    },
  );
}

String tripDateRange(BuildContext context, TripDetails details) {
  final dates = MaterialLocalizations.of(context);
  final first = details.startDate;
  final last = details.endDate;
  if (first == last) return dates.formatShortMonthDay(first);
  if (first.year != last.year) {
    return '${dates.formatShortDate(first)} – ${dates.formatShortDate(last)}';
  }
  final start = first.month == last.month
      ? '${first.day}'
      : dates.formatShortMonthDay(first);
  return '$start–${dates.formatShortMonthDay(last)}';
}

String tripStatus(TripDetails details) {
  final today = DateUtils.dateOnly(DateTime.now());
  if (today.isBefore(details.startDate)) return 'Предстоящая';
  if (today.isAfter(details.endDate)) return 'Завершена';
  return 'В поездке';
}

String tripBudget(Trip trip) =>
    '${formatTripAmount(trip.details.budgetKopecks)}\u00a0${trip.currency == 'RUB' ? '₽' : trip.currency}';

String formatTripAmount(int kopecks) => formatRubleAmount(kopecks);

class TripCoverPreview extends StatelessWidget {
  const TripCoverPreview({super.key, required this.cover});

  final TripCover cover;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 10,
    children: [
      ClipRRect(
        borderRadius: buttonRadius,
        child: Image.memory(
          cover.bytes,
          height: 136,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox(height: 136),
        ),
      ),
      TripSurface(
        radius: fieldRadius,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              'Фото из галереи',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontSize: 11),
            ),
            Text(cover.filename, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    ],
  );
}
