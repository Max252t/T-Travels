class TripNotification {
  const TripNotification({
    required this.id,
    required this.tripId,
    required this.actorId,
    required this.eventType,
    required this.createdAt,
    required this.isRead,
  });

  final String id;
  final String tripId;
  final String actorId;
  final String eventType;
  final DateTime createdAt;
  final bool isRead;

  TripNotification asRead() => TripNotification(
    id: id,
    tripId: tripId,
    actorId: actorId,
    eventType: eventType,
    createdAt: createdAt,
    isRead: true,
  );
}
