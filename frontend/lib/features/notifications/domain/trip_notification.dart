class TripNotification {
  const TripNotification({
    required this.id,
    required this.tripId,
    required this.actorId,
    required this.eventType,
    required this.createdAt,
    required this.readAt,
  });

  final String id;
  final String tripId;
  final String actorId;
  final String eventType;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get isRead => readAt != null;
}
