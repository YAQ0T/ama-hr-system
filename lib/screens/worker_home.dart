import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/format.dart';
import '../widgets/self_punch_card.dart';
import '../widgets/section_card.dart';

class WorkerHome extends StatelessWidget {
  const WorkerHome({super.key, required this.appState, required this.user});
  final AppState appState;
  final User user;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelfPunchCard(appState: appState, user: user),
          const SizedBox(height: 16),
          SectionCard(
            title: 'اليوم',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Builder(
                  builder: (_) {
                    final last = appState.lastPunch(user.id);
                    if (last == null) return const Text('آخر حركة: —');
                    final label = last.type == PunchType.clockIn
                        ? 'تسجيل دخول في ${formatTime(last.timestamp)}'
                        : 'تسجيل خروج في ${formatTime(last.timestamp)}';
                    return Text('آخر حركة: $label');
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'تعديل سجل',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('أرسل طلب تصحيح لمديرك.'),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: () => _promptCorrection(context),
                  child: const Text('طلب تصحيح'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: () => _exportSelf(context),
                  child: const Text('تصدير بياناتي'),
                ),
                const SizedBox(height: 8),
                if (appState.corrections.where((c) => c.userId == user.id).isNotEmpty)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: appState.corrections
                        .where((c) => c.userId == user.id)
                        .map((c) => Text(
                              'طلب: ${c.note ?? ''} • ${c.status.name}',
                            ))
                        .toList(),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _promptCorrection(BuildContext context) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Request a correction'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Example: Forgot to clock out yesterday at 5:10pm',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await appState.requestCorrection(userId: user.id, note: controller.text.trim());
              if (context.mounted) Navigator.of(context).pop();
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Request sent to manager')));
              }
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  void _exportSelf(BuildContext context) {
    final now = DateTime.now();
    DateTime start = DateTime(now.year, now.month, now.day);
    DateTime end = start.add(const Duration(days: 1));
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setState) {
        return AlertDialog(
          title: const Text('Export my data'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: start,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now(),
                  );
                  if (picked != null) setState(() => start = picked);
                },
                child: Text('Start: ${formatDate(start)}'),
              ),
              TextButton(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: end,
                    firstDate: DateTime(2020),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                  );
                  if (picked != null) setState(() => end = picked);
                },
                child: Text('End: ${formatDate(end)}'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final data = await appState.exportForUser(
                  userId: user.id,
                  start: DateTime(start.year, start.month, start.day),
                  end: DateTime(end.year, end.month, end.day, 23, 59, 59),
                );
                if (!context.mounted) return;
                Navigator.pop(context);
                showModalBottomSheet(
                  context: context,
                  builder: (context) => Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total hours: ${data['totalHours']?.toStringAsFixed(2) ?? '0'}'),
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 180,
                          child: SingleChildScrollView(
                            child: Text(localizeCsv(data['csv'] as String), style: const TextStyle(fontFamily: 'monospace')),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: localizeCsv(data['csv'] as String)));
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('CSV copied with local times')));
                                }
                              },
                              child: const Text('Copy CSV (local time)'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: const Text('Export'),
            ),
          ],
        );
      }),
    );
  }
}
