class LoginRequest {
  LoginRequest({
    required this.id,
    required this.userId,
    required this.deviceId,
    required this.status,
    required this.createdAt,
    this.actedBy,
  });

  final String id;
  final String userId;
  final String deviceId;
  final String status;
  final DateTime createdAt;
  final String? actedBy;

  factory LoginRequest.fromJson(Map<String, dynamic> json) {
    return LoginRequest(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      deviceId: json['device_id'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      actedBy: json['acted_by'] as String?,
    );
  }
}
