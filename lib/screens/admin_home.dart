import 'package:flutter/material.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/format.dart';
import '../utils/network_policy.dart';
import '../widgets/correction_review_dialog.dart';
import '../widgets/section_card.dart';

class AdminHome extends StatelessWidget {
  const AdminHome({super.key, required this.appState, required this.user});
  final AppState appState;
  final User user;

  @override
  Widget build(BuildContext context) {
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
          if (appState.loginRequests.isNotEmpty)
            SectionCard(
              title: 'Login approvals',
              child: Column(
                children: appState.loginRequests
                    .map(
                      (r) => ListTile(
                        dense: true,
                        title: Text(appState.findUser(r.userId)?.name ?? r.userId),
                        subtitle: Text('Device: ${r.deviceId} • Requested ${formatTime(r.createdAt)}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.close, color: Colors.red),
                              onPressed: () => appState.actOnLoginRequest(id: r.id, status: 'rejected'),
                            ),
                            IconButton(
                              icon: const Icon(Icons.check, color: Colors.green),
                              onPressed: () => appState.actOnLoginRequest(id: r.id, status: 'approved'),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
          if (appState.loginRequests.isNotEmpty) const SizedBox(height: 12),
          SectionCard(
            title: 'Corrections (admin can approve)',
            child: appState.corrections.isEmpty
                ? const Text('No pending requests.')
                : Column(
                    children: appState.corrections
                        .where((c) => c.status == CorrectionStatus.pending)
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
          const SizedBox(height: 12),
          SectionCard(
            title: 'Quick actions',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(label: const Text('Add user'), onPressed: () => _openAddUser(context)),
                ActionChip(label: const Text('Set holiday'), onPressed: () => _openAddHoliday(context)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Network login policy',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  appState.allowedNetworks.isEmpty
                      ? 'Any network can be used to log in.'
                      : 'Allowed Wi-Fi: ${appState.allowedNetworks.join(', ')}',
                ),
                const SizedBox(height: 8),
                FilledButton.tonal(
                  onPressed: () => _openNetworkPolicy(context),
                  child: const Text('Edit allowed networks'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'All users',
            child: Column(
              children: appState.users
                  .map(
                    (u) => ListTile(
                      dense: true,
                      leading: Icon(u.role == UserRole.admin ? Icons.shield : u.role == UserRole.manager ? Icons.manage_accounts : Icons.badge),
                      title: Text(u.name),
                      subtitle: Text('Role: ${u.role.name} • Team: ${u.team ?? '—'} • Username: ${u.username} • Target: ${u.targetHours ?? '-'}h'),
                      trailing: IconButton(
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => _showUserActions(context, u),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Holidays',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: appState.holidays
                  .map(
                    (h) => ListTile(
                      dense: true,
                      title: Text('${formatDate(h.day)} · ${h.label}'),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit),
                            onPressed: () => _openEditHoliday(context, h),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: () => appState.removeHoliday(h.id),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }

  void _openAddUser(BuildContext context) {
    final username = TextEditingController();
    final name = TextEditingController();
    final password = TextEditingController();
    final team = TextEditingController();
    UserRole role = UserRole.worker;
    final target = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add user'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: username, decoration: const InputDecoration(labelText: 'Username')),
              const SizedBox(height: 8),
              TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 8),
              TextField(controller: password, decoration: const InputDecoration(labelText: 'Password'), obscureText: true),
              const SizedBox(height: 8),
              DropdownButtonFormField<UserRole>(
                initialValue: role,
                items: UserRole.values.map((r) => DropdownMenuItem(value: r, child: Text(r.name))).toList(),
                onChanged: (val) => role = val ?? role,
                decoration: const InputDecoration(labelText: 'Role'),
              ),
              const SizedBox(height: 8),
              TextField(controller: team, decoration: const InputDecoration(labelText: 'Team (optional)')),
              const SizedBox(height: 8),
              TextField(
                controller: target,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Target hours per day (optional)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                await appState.addUser(
                  username: username.text.trim(),
                  name: name.text.trim(),
                  password: password.text,
                  role: role,
                  team: team.text.trim().isEmpty ? null : team.text.trim(),
                  targetHours: int.tryParse(target.text.trim()),
                );
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _openNetworkPolicy(BuildContext context) {
    final controller = TextEditingController(text: appState.allowedNetworks.join(', '));
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Allowed Wi-Fi networks'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Only these SSIDs can be used to login. Leave empty to allow any network.'),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'SSIDs (comma separated)',
                hintText: 'OfficeWifi, BranchWifi',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await appState.updateAllowedNetworks(parseAllowedNetworks(controller.text));
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _openAddHoliday(BuildContext context) {
    final day = TextEditingController();
    final label = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add holiday'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: day, decoration: const InputDecoration(labelText: 'Day (YYYY-MM-DD)')),
            const SizedBox(height: 8),
            TextField(controller: label, decoration: const InputDecoration(labelText: 'Label')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                await appState.addHoliday(day: day.text.trim(), label: label.text.trim());
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _openEditHoliday(BuildContext context, Holiday holiday) {
    final day = TextEditingController(text: formatDate(holiday.day));
    final label = TextEditingController(text: holiday.label);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Edit holiday'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: day, decoration: const InputDecoration(labelText: 'Day (YYYY-MM-DD)')),
            const SizedBox(height: 8),
            TextField(controller: label, decoration: const InputDecoration(labelText: 'Label')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              try {
                await appState.editHoliday(id: holiday.id, day: day.text.trim(), label: label.text.trim());
                if (context.mounted) Navigator.pop(context);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _changePassword(BuildContext context, User user) {
    final password = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Change password for ${user.name}'),
        content: TextField(controller: password, decoration: const InputDecoration(labelText: 'New password'), obscureText: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await appState.changeUserPassword(user.id, password.text);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _deleteUser(BuildContext context, User user) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${user.name}?'),
        content: const Text('This will remove the user and punches.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              await appState.removeUser(user.id);
              if (context.mounted) Navigator.pop(context);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }

  void _showUserActions(BuildContext context, User user) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_calendar),
              title: const Text('Edit punches'),
              onTap: () {
                Navigator.pop(context);
                _openPunchEditor(context, user);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Edit user'),
              onTap: () {
                Navigator.pop(context);
                _openEditUser(context, user);
              },
            ),
            ListTile(
              leading: const Icon(Icons.lock_reset),
              title: const Text('Change password'),
              onTap: () {
                Navigator.pop(context);
                _changePassword(context, user);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete, color: Colors.red),
              title: const Text('Delete'),
              onTap: () {
                Navigator.pop(context);
                _deleteUser(context, user);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _openEditUser(BuildContext context, User user) {
    final username = TextEditingController(text: user.username);
    final name = TextEditingController(text: user.name);
    final team = TextEditingController(text: user.team ?? '');
    final target = TextEditingController(text: user.targetHours?.toString() ?? '');
    UserRole role = user.role;
    bool active = user.active;
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setState) {
        return AlertDialog(
          title: Text('Edit ${user.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: username, decoration: const InputDecoration(labelText: 'Username')),
                const SizedBox(height: 8),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
                const SizedBox(height: 8),
                DropdownButton<UserRole>(
                  value: role,
                  items: UserRole.values.map((r) => DropdownMenuItem(value: r, child: Text(r.name))).toList(),
                  onChanged: (r) => setState(() => role = r ?? role),
                ),
                const SizedBox(height: 8),
                TextField(controller: team, decoration: const InputDecoration(labelText: 'Team')),
                const SizedBox(height: 8),
                TextField(
                  controller: target,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Target hours'),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('Active'),
                  value: active,
                  onChanged: (v) => setState(() => active = v),
                  contentPadding: EdgeInsets.zero,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final targetVal = int.tryParse(target.text.trim());
                final updated = await appState.updateUser(
                  id: user.id,
                  username: username.text.trim(),
                  name: name.text.trim(),
                  role: role,
                  team: team.text.trim().isEmpty ? null : team.text.trim(),
                  active: active,
                  targetHours: targetVal,
                );
                if (updated != null && context.mounted) {
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('User updated')));
                } else if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to update user')));
                }
              },
              child: const Text('Save'),
            ),
          ],
        );
      }),
    );
  }

  void _openPunchEditor(BuildContext context, User member) {
    final actor = appState.currentUser;
    DateTime selectedDate = appState.currentDate;
    List<Punch> punches = [];
    bool loading = true;
    bool initialized = false;

    Future<void> loadPunches(StateSetter setState) async {
      setState(() => loading = true);
      final start = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
      final end = start.add(const Duration(days: 1));
      final fetched = await appState.api.fetchPunches(userId: member.id, start: start, end: end);
      setState(() {
        punches = fetched..sort((a, b) => a.timestamp.compareTo(b.timestamp));
        loading = false;
      });
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) {
          if (!initialized) {
            initialized = true;
            loadPunches(setState);
          }
          final allowEdits = actor?.role == UserRole.manager ? isSameDay(selectedDate, DateTime.now()) : true;
          final messenger = ScaffoldMessenger.of(context);

          Future<void> addOrEditPunch({
            required bool isAdd,
            Punch? punch,
          }) async {
            PunchType type = punch?.type ?? PunchType.clockIn;
            TimeOfDay time = punch != null ? TimeOfDay.fromDateTime(punch.timestamp) : TimeOfDay.now();
            await showDialog(
              context: context,
              builder: (context) => StatefulBuilder(
                builder: (context, innerSetState) {
                  return AlertDialog(
                    title: Text(isAdd ? 'Add punch' : 'Edit punch'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DropdownButton<PunchType>(
                          value: type,
                          items: PunchType.values.map((t) => DropdownMenuItem(value: t, child: Text(t.name))).toList(),
                          onChanged: (v) => innerSetState(() => type = v ?? type),
                        ),
                        TextButton(
                          onPressed: () async {
                            final picked = await showTimePicker(context: context, initialTime: time);
                            if (picked != null) innerSetState(() => time = picked);
                          },
                          child: Text('Time: ${time.format(context)}'),
                        ),
                      ],
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                      FilledButton(
                        onPressed: () async {
                          final dt = DateTime(selectedDate.year, selectedDate.month, selectedDate.day, time.hour, time.minute);
                          try {
                            if (isAdd) {
                              await appState.api.addPunch(userId: member.id, type: type, occurredAt: dt);
                            } else if (punch != null) {
                              await appState.api.updatePunch(id: punch.id, occurredAt: dt, type: type);
                            }
                            await loadPunches(setState);
                            if (context.mounted) Navigator.pop(context);
                            messenger.showSnackBar(const SnackBar(content: Text('Punch saved')));
                          } catch (_) {
                            messenger.showSnackBar(const SnackBar(content: Text('Failed to save punch')));
                          }
                        },
                        child: const Text('Save'),
                      ),
                    ],
                  );
                },
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 16,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Edit punches for ${member.name} (${formatDate(selectedDate)})'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: selectedDate,
                            firstDate: DateTime(2020),
                            lastDate: DateTime.now(),
                          );
                          if (picked != null) {
                            setState(() => selectedDate = picked);
                            await loadPunches(setState);
                          }
                        },
                        child: const Text('Change day'),
                      ),
                      const SizedBox(width: 8),
                      if (!allowEdits) const Text('Managers: today only', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text('Add punch:'),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: allowEdits ? () => addOrEditPunch(isAdd: true) : null,
                        child: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (loading) const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator()),
                  if (!loading && punches.isEmpty) const Text('No punches for this day'),
                  ...punches.map(
                    (p) => ListTile(
                      title: Text('${p.type.name.toUpperCase()} at ${formatTime(p.timestamp)}'),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.swap_vert),
                            onPressed: allowEdits
                                ? () async {
                                    final newType = p.type == PunchType.clockIn ? PunchType.clockOut : PunchType.clockIn;
                                    try {
                                      await appState.api.updatePunch(id: p.id, type: newType);
                                      await loadPunches(setState);
                                      messenger.showSnackBar(const SnackBar(content: Text('Punch updated')));
                                    } catch (_) {
                                      messenger.showSnackBar(const SnackBar(content: Text('Failed to update punch')));
                                    }
                                  }
                                : null,
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit),
                            onPressed: allowEdits ? () => addOrEditPunch(isAdd: false, punch: p) : null,
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete, color: Colors.red),
                            onPressed: allowEdits
                                ? () async {
                                    try {
                                      await appState.api.deletePunch(p.id);
                                      await loadPunches(setState);
                                      messenger.showSnackBar(const SnackBar(content: Text('Punch removed')));
                                    } catch (_) {
                                      messenger.showSnackBar(const SnackBar(content: Text('Failed to remove punch')));
                                    }
                                  }
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _reviewCorrection(BuildContext context, CorrectionRequest correction) {
    showReviewCorrectionDialog(context: context, appState: appState, correction: correction);
  }
}
