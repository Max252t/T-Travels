enum TripMemberRole { owner, member }

class TripMember {
  const TripMember({
    required this.userId,
    required this.name,
    required this.role,
    this.avatarPath,
  });

  factory TripMember.fromJson(Object? value) {
    final json = value as Map<String, dynamic>;
    return TripMember(
      userId: json['user_id'] as String,
      name: json['name'] as String,
      role: TripMemberRole.values.byName(json['role'] as String),
      avatarPath: json['avatar_url'] as String?,
    );
  }

  final String userId;
  final String name;
  final TripMemberRole role;
  final String? avatarPath;
}
