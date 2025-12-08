import 'package:flutter/material.dart';

import '../models/models.dart';
import '../utils/format.dart';

class AuditLogList extends StatelessWidget {
  const AuditLogList({super.key, required this.logs});
  final List<AuditLog> logs;

  @override
  Widget build(BuildContext context) {
    if (logs.isEmpty) return const Text('No activity yet.');
    return Column(
      children: logs.map((log) {
        final who = log.actorName ?? log.actorUsername ?? log.actorId ?? 'system';
        final target = log.targetName ?? log.targetUsername ?? log.targetId ?? '';
        final when = '${formatDate(log.createdAt)} ${formatTime(log.createdAt)}';
        final details = _formatAuditMeta(log);
        return ListTile(
          dense: true,
          title: Text(target.isEmpty ? '${log.action} • $who' : '${log.action} • $who → $target'),
          subtitle: Text(details.isEmpty ? when : '$when • $details'),
          trailing: target.isNotEmpty ? Text(target) : null,
        );
      }).toList(),
    );
  }
}

String _formatAuditMeta(AuditLog log) {
  final meta = log.meta;
  if (meta == null || meta.isEmpty) return '';

  if (log.action == 'punch:update') {
    final changes = meta['changes'];
    if (changes is Map) {
      final parts = <String>[];
      changes.forEach((key, value) {
        if (value is Map && value.containsKey('from') && value.containsKey('to')) {
          if (key == 'occurredAt') {
            final from = DateTime.tryParse(value['from']?.toString() ?? '');
            final to = DateTime.tryParse(value['to']?.toString() ?? '');
            final fromStr = from != null ? formatTimestamp(from.toLocal()) : (value['from']?.toString() ?? '');
            final toStr = to != null ? formatTimestamp(to.toLocal()) : (value['to']?.toString() ?? '');
            parts.add('time: $fromStr → $toStr');
          } else {
            parts.add('$key: ${value['from']} → ${value['to']}');
          }
        }
      });
      if (parts.isNotEmpty) return parts.join(' | ');
    }
  }

  if (log.action.startsWith('punch')) {
    if (meta['nextType'] != null) return 'type: ${meta['nextType']}';
    if (meta['punchId'] != null) return 'punchId: ${meta['punchId']}';
  }
  if (meta['deviceId'] != null) return 'device: ${meta['deviceId']}';

  return meta.entries.map((e) => '${e.key}: ${e.value}').join(' | ');
}
