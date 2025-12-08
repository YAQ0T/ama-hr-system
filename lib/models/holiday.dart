class Holiday {
  Holiday({required this.id, required this.day, required this.label});
  final String id;
  final DateTime day;
  final String label;

  factory Holiday.fromJson(Map<String, dynamic> json) {
    return Holiday(
      id: json['id'] as String,
      day: DateTime.parse(json['day'] as String).toLocal(),
      label: json['label'] as String,
    );
  }
}
