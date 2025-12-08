class AuditLog {
  AuditLog({
    required this.id,
    required this.action,
    required this.createdAt,
    this.actorId,
    this.targetId,
    this.targetName,
    this.targetUsername,
    this.actorName,
    this.actorUsername,
    this.meta,
  });

  final String id;
  final String action;
  final DateTime createdAt;
  final String? actorId;
  final String? targetId;
  final String? targetName;
  final String? targetUsername;
  final String? actorName;
  final String? actorUsername;
  final Map<String, dynamic>? meta;

  factory AuditLog.fromJson(Map<String, dynamic> json) {
    return AuditLog(
      id: json['id'] as String,
      action: json['action'] as String,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      actorId: json['actor_id'] as String?,
      targetId: json['target_id'] as String?,
      targetName: json['target_name'] as String?,
      targetUsername: json['target_username'] as String?,
      actorName: json['actor_name'] as String?,
      actorUsername: json['actor_username'] as String?,
      meta: (json['meta'] as Map?)?.map((k, v) => MapEntry(k as String, v)),
    );
  }
}
