import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/format.dart';
import '../widgets/section_card.dart';

class ReportsView extends StatelessWidget {
  const ReportsView({super.key, required this.appState, required this.user});
  final AppState appState;
  final User user;

  @override
  Widget build(BuildContext context) {
    final relevantUsers = user.role == UserRole.admin ? appState.users : appState.users.where((u) => u.team == user.team);
    final totalPunches = appState.punches.where((p) {
      if (user.role == UserRole.admin) return true;
      final member = appState.findUser(p.userId);
      return member?.team == user.team;
    }).length;
    final activeCount = relevantUsers.where((u) => appState.isClockedIn(u.id)).length;

    return RefreshIndicator(
      onRefresh: appState.refreshAll,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              const Text('Day: ', style: TextStyle(fontWeight: FontWeight.w700)),
              TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: appState.currentDate,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) appState.setDate(picked);
                },
                child: Text(formatDate(appState.currentDate)),
              ),
            ],
          ),
          SectionCard(
            title: 'Overview',
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                _metric('Active now', '$activeCount', Icons.play_arrow, onTap: () => _showActiveUsers(context)),
                _metric('Total punches', '$totalPunches', Icons.schedule),
                _metric('Pending fixes', '${appState.pendingCorrectionsForTeam(user).length}', Icons.edit_note),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Latest punches',
            child: Column(
              children: appState.punches.take(8).map((p) {
                final member = appState.findUser(p.userId) ?? user;
                final color = p.type == PunchType.clockIn ? Colors.green : Colors.orange;
                return ListTile(
                  dense: true,
                  leading: Icon(Icons.fiber_manual_record, color: color, size: 14),
                  title: Text(member.name),
                  subtitle: Text('${formatDate(p.timestamp)} at ${formatTime(p.timestamp)}'),
                  trailing: Text(p.type == PunchType.clockIn ? 'IN' : 'OUT'),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(String title, String value, IconData icon, {VoidCallback? onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 160,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black12)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: Colors.teal),
            const SizedBox(height: 8),
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            Text(title),
          ],
        ),
      ),
    );
  }

  void _showActiveUsers(BuildContext context) {
    final activeUsers = appState.users.where((u) => appState.isClockedIn(u.id)).map((u) {
      final last = appState.lastPunch(u.id);
      final duration = last != null ? DateTime.now().difference(last.timestamp) : Duration.zero;
      return (user: u, last: last, duration: duration);
    }).toList()
      ..sort((a, b) => b.duration.compareTo(a.duration));

    String fmt(Duration d) {
      final h = d.inHours;
      final m = d.inMinutes.remainder(60);
      if (h > 0) return '${h}h ${m}m';
      return '${m}m';
    }

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: activeUsers.isEmpty
              ? const Text('No active users right now.')
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Active users', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    const SizedBox(height: 12),
                    ...activeUsers.map((entry) {
                      final last = entry.last;
                      final since = last != null ? formatTime(last.timestamp) : '—';
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.play_arrow, color: Colors.green),
                        title: Text(entry.user.name),
                        subtitle: Text('Since $since • ${fmt(entry.duration)}'),
                      );
                    }),
                  ],
                ),
        ),
      ),
    );
  }
}
