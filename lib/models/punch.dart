enum PunchType { clockIn, clockOut }

class Punch {
  Punch({
    required this.id,
    required this.userId,
    required this.timestamp,
    required this.type,
    required this.source,
  });

  final String id;
  final String userId;
  final DateTime timestamp;
  final PunchType type;
  final String source;

  factory Punch.fromJson(Map<String, dynamic> json) {
    return Punch(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      timestamp: DateTime.parse(json['occurred_at'] as String).toLocal(),
      type: (json['type'] as String) == 'clockOut' ? PunchType.clockOut : PunchType.clockIn,
      source: json['source'] as String? ?? 'kiosk',
    );
  }
}
