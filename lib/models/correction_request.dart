enum CorrectionStatus { pending, approved, rejected }

class CorrectionRequest {
  CorrectionRequest({
    required this.id,
    required this.userId,
    required this.note,
    required this.status,
    required this.createdAt,
    this.suggestedIn,
    this.suggestedOut,
    this.actedBy,
    this.actedAt,
  });

  final String id;
  final String userId;
  final String? note;
  final DateTime createdAt;
  final DateTime? suggestedIn;
  final DateTime? suggestedOut;
  final CorrectionStatus status;
  final String? actedBy;
  final DateTime? actedAt;

  factory CorrectionRequest.fromJson(Map<String, dynamic> json) {
    return CorrectionRequest(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      note: json['note'] as String?,
      suggestedIn: json['suggested_in'] != null ? DateTime.parse(json['suggested_in'] as String).toLocal() : null,
      suggestedOut: json['suggested_out'] != null ? DateTime.parse(json['suggested_out'] as String).toLocal() : null,
      status: CorrectionStatus.values.firstWhere(
        (c) => c.name == (json['status'] as String),
        orElse: () => CorrectionStatus.pending,
      ),
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      actedBy: json['acted_by'] as String?,
      actedAt: json['acted_at'] != null ? DateTime.parse(json['acted_at'] as String).toLocal() : null,
    );
  }
}
