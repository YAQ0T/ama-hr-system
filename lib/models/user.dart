enum UserRole { admin, manager, worker }

UserRole roleFromString(String value) {
  return UserRole.values.firstWhere((r) => r.name == value, orElse: () => UserRole.worker);
}

class User {
  User({
    required this.id,
    required this.username,
    required this.name,
    required this.role,
    required this.team,
    required this.active,
    this.targetHours,
  });

  final String id;
  final String username;
  final String name;
  final UserRole role;
  final String? team;
  final bool active;
  final int? targetHours;

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String,
      username: json['username'] as String? ?? '',
      name: json['name'] as String,
      role: roleFromString(json['role'] as String),
      team: json['team'] as String?,
      active: (json['active'] as bool?) ?? true,
      targetHours: (json['target_hours'] as int?),
    );
  }
}
