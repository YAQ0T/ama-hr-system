import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/format.dart';
import '../widgets/correction_review_dialog.dart';
import '../widgets/section_card.dart';
import '../widgets/self_punch_card.dart';

class ManagerHome extends StatelessWidget {
  const ManagerHome({super.key, required this.appState, required this.user});
  final AppState appState;
  final User user;

  @override
  Widget build(BuildContext context) {
    final team = appState.teamMembersFor(user);
    final pending = appState.pendingCorrectionsForTeam(user);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SelfPunchCard(appState: appState, user: user),
        const SizedBox(height: 12),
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
          title: 'Team status',
          child: Column(children: team.map((member) => _personRow(context, member)).toList()),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: 'Corrections',
          child: pending.isEmpty
              ? const Text('No pending requests.')
              : Column(
                  children: pending
                      .map(
                        (c) => ListTile(
                          onTap: () => _reviewCorrection(context, c),
                          title: Text(appState.findUser(c.userId)?.name ?? 'Worker'),
                          subtitle: Text((c.note ?? '').isNotEmpty ? c.note! : 'No note provided'),
                          trailing: IconButton(
                            tooltip: 'Review request',
                            icon: const Icon(Icons.visibility_outlined),
                            onPressed: () => _reviewCorrection(context, c),
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }

  Widget _personRow(BuildContext context, User member) {
    final inNow = appState.isClockedIn(member.id);
    final last = appState.lastPunch(member.id);
    final label = inNow ? 'IN since ${last != null ? formatTime(last.timestamp) : '—'}' : 'OUT';
    final color = inNow ? Colors.green : Colors.orange;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        backgroundColor: color.withAlpha((0.15 * 255).round()),
        child: Icon(inNow ? Icons.login : Icons.logout, color: color),
      ),
      title: Text(member.name),
      subtitle: Text('Team ${member.team ?? 'n/a'} • $label'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(icon: const Icon(Icons.edit_calendar), onPressed: () => _openPunchEditor(context, member)),
          FilledButton.tonal(
            onPressed: () => _openCorrectionDialog(context, member),
            child: const Text('Request fix'),
          ),
        ],
      ),
    );
  }

  void _openCorrectionDialog(BuildContext context, User member) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Add correction for ${member.name}'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Example: Set clock-in 08:55 today'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await appState.requestCorrection(userId: member.id, note: 'Manager note: ${controller.text.trim()}');
              if (context.mounted) Navigator.pop(context);
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Added correction request')));
            },
            child: const Text('Submit'),
          ),
        ],
      ),
    );
  }

  void _openPunchEditor(BuildContext context, User member) {
    final punches = appState.punchesForUser(member.id);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        final bottomInset = MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 16;
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Edit punches for ${member.name} (${formatDate(appState.currentDate)})'),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Add punch:'),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          PunchType type = PunchType.clockIn;
                          TimeOfDay time = TimeOfDay.now();
                          await showDialog(
                            context: context,
                            builder: (context) => StatefulBuilder(builder: (context, setState) {
                              return AlertDialog(
                                title: const Text('Add punch'),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    DropdownButton<PunchType>(
                                      value: type,
                                      items: PunchType.values.map((t) => DropdownMenuItem(value: t, child: Text(t.name))).toList(),
                                      onChanged: (v) => setState(() => type = v ?? type),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        final picked = await showTimePicker(context: context, initialTime: time);
                                        if (picked != null) setState(() => time = picked);
                                      },
                                      child: Text('Time: ${time.format(context)}'),
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                                  FilledButton(
                                    onPressed: () async {
                                      final dt = DateTime(
                                        appState.currentDate.year,
                                        appState.currentDate.month,
                                        appState.currentDate.day,
                                        time.hour,
                                        time.minute,
                                      );
                                      await appState.addPunch(userId: member.id, type: type, occurredAt: dt);
                                      if (context.mounted) Navigator.pop(context);
                                    },
                                    child: const Text('Save'),
                                  ),
                                ],
                              );
                            }),
                          );
                        },
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (punches.isEmpty) const Text('No punches for this day'),
                  ...punches.map(
                    (p) => ListTile(
                      title: Text('${p.type.name.toUpperCase()} at ${formatTime(p.timestamp)}'),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.swap_vert),
                            onPressed: () async {
                              final newType = p.type == PunchType.clockIn ? PunchType.clockOut : PunchType.clockIn;
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                await appState.updatePunch(id: p.id, type: newType);
                                if (!context.mounted) return;
                                messenger.showSnackBar(const SnackBar(content: Text('Punch updated')));
                              } catch (_) {
                                messenger.showSnackBar(const SnackBar(content: Text('Failed to update punch')));
                              }
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit),
                            onPressed: () async {
                              final newTime = await showTimePicker(
                                context: context,
                                initialTime: TimeOfDay.fromDateTime(p.timestamp),
                              );
                              if (!context.mounted || newTime == null) return;
                                final updatedDate = DateTime(
                                  appState.currentDate.year,
                                  appState.currentDate.month,
                                  appState.currentDate.day,
                                  newTime.hour,
                                  newTime.minute,
                                );
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                await appState.updatePunch(id: p.id, occurredAt: updatedDate);
                                messenger.showSnackBar(const SnackBar(content: Text('Punch updated')));
                              } catch (_) {
                                messenger.showSnackBar(const SnackBar(content: Text('Failed to update punch')));
                              }
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                await appState.deletePunch(p.id);
                                if (!context.mounted) return;
                                messenger.showSnackBar(const SnackBar(content: Text('Punch removed')));
                              } catch (_) {
                                messenger.showSnackBar(const SnackBar(content: Text('Failed to remove punch')));
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _reviewCorrection(BuildContext context, CorrectionRequest correction) {
    showReviewCorrectionDialog(context: context, appState: appState, correction: correction);
  }
}
