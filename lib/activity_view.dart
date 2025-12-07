import 'package:flutter/material.dart';

import 'main.dart';

class ActivityView extends StatefulWidget {
  const ActivityView({super.key, required this.appState});
  final AppState appState;

  @override
  State<ActivityView> createState() => _ActivityViewState();
}

class _ActivityViewState extends State<ActivityView> {
  DateTimeRange? _range;
  List<AuditLog> _logs = [];
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _logs = widget.appState.auditLogs;
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2023),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _range ??
          DateTimeRange(
            start: DateTime(now.year, now.month, now.day - 7),
            end: DateTime(now.year, now.month, now.day),
          ),
    );
    if (picked != null) {
      setState(() => _loading = true);
      final newLogs = await widget.appState.loadAuditLogs(
        limit: 300,
        start: DateTime(picked.start.year, picked.start.month, picked.start.day),
        end: DateTime(picked.end.year, picked.end.month, picked.end.day, 23, 59, 59),
      );
      if (!mounted) return;
      setState(() {
        _range = picked;
        _logs = newLogs;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        final refreshed = await widget.appState.loadAuditLogs(limit: 200);
        setState(() => _logs = refreshed);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Wrap(
              spacing: 8,
              children: [
                FilledButton.tonal(onPressed: _pickRange, child: const Text('Filter by date')),
                if (_range != null)
                  Text(
                    '${_formatDate(_range!.start)} → ${_formatDate(_range!.end)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (!_loading) AuditLogList(logs: _logs),
        ],
      ),
    );
  }
}

String _formatDate(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '${time.year}-$month-$day';
}
