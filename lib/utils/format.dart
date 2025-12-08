String formatTime(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  final suffix = time.hour >= 12 ? 'pm' : 'am';
  return '$hour:$minute$suffix';
}

String formatDate(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '${time.year}-$month-$day';
}

String formatTimestamp(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  final second = time.second.toString().padLeft(2, '0');
  return '${time.year}-$month-$day $hour:$minute:$second';
}

String localizeCsv(String csv) {
  String convert(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return value;
    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      final local = parsed.isUtc
          ? parsed.toLocal()
          : DateTime.utc(parsed.year, parsed.month, parsed.day, parsed.hour, parsed.minute, parsed.second).toLocal();
      return formatTimestamp(local);
    }
    return value;
  }

  final lines = csv.split('\n');
  return lines.map((line) {
    final parts = line.split(',');
    return parts.map(convert).join(',');
  }).join('\n');
}

bool isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}
