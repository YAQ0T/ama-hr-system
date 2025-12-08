import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../utils/format.dart';
import 'activity_view.dart';
import 'admin_home.dart';
import 'manager_home.dart';
import 'reports_view.dart';
import 'worker_home.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.appState, required this.user});
  final AppState appState;
  final User user;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    widget.appState.refreshAll();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.user;
    final tabs = _buildTabs(user);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${user.name.split(' ').first} · ${user.role.name.toUpperCase()}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: widget.appState.refreshAll,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Export CSV',
            onPressed: () => _showExport(context),
            icon: const Icon(Icons.file_download_outlined),
          ),
          IconButton(
            tooltip: 'Logout',
            onPressed: widget.appState.logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: widget.appState.busy
          ? const Center(child: CircularProgressIndicator())
          : AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: tabs[_tab]),
      bottomNavigationBar: _buildNav(tabs),
    );
  }

  List<Widget> _buildTabs(User user) {
    if (user.role == UserRole.worker) {
      return [WorkerHome(appState: widget.appState, user: user)];
    }
    if (user.role == UserRole.manager) {
      return [
        ManagerHome(appState: widget.appState, user: user),
        ReportsView(appState: widget.appState, user: user),
      ];
    }
    return [
      AdminHome(appState: widget.appState, user: user),
      ReportsView(appState: widget.appState, user: user),
      ActivityView(appState: widget.appState),
    ];
  }

  Widget? _buildNav(List<Widget> tabs) {
    final user = widget.user;
    if (tabs.length == 1) return null;
    List<NavigationDestination> destinations;
    if (user.role == UserRole.manager) {
      destinations = const [
        NavigationDestination(icon: Icon(Icons.group), label: 'Team'),
        NavigationDestination(icon: Icon(Icons.insights_outlined), label: 'Reports'),
      ];
    } else if (user.role == UserRole.admin) {
      destinations = const [
        NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Overview'),
        NavigationDestination(icon: Icon(Icons.bar_chart_outlined), label: 'Reports'),
        NavigationDestination(icon: Icon(Icons.history), label: 'Activity'),
      ];
    } else {
      destinations = const [
        NavigationDestination(icon: Icon(Icons.dashboard_outlined), label: 'Overview'),
        NavigationDestination(icon: Icon(Icons.bar_chart_outlined), label: 'Reports'),
      ];
    }
    return NavigationBar(
      selectedIndex: _tab,
      onDestinationSelected: (value) => setState(() => _tab = value),
      destinations: destinations,
    );
  }

  void _showExport(BuildContext context) async {
    final now = DateTime.now();
    DateTime start = DateTime(now.year, now.month, now.day);
    DateTime end = start.add(const Duration(days: 1));
    final users = () {
      if (widget.user.role == UserRole.admin) return widget.appState.users;
      if (widget.user.role == UserRole.manager) {
        final team = widget.appState.teamMembersFor(widget.user);
        if (!team.any((u) => u.id == widget.user.id)) {
          return [...team, widget.user];
        }
        return team;
      }
      return [widget.user];
    }();
    if (users.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No users to export')));
      }
      return;
    }
    User selectedUser = users.firstWhere((u) => u.id == widget.user.id, orElse: () => users.first);

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setState) {
        return AlertDialog(
          title: const Text('Export CSV'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButton<User>(
                value: selectedUser,
                onChanged: (val) => setState(() => selectedUser = val ?? selectedUser),
                items: users.map((u) => DropdownMenuItem(value: u, child: Text(u.name))).toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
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
                  ),
                  Expanded(
                    child: TextButton(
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
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                try {
                  final data = await widget.appState.exportForUser(
                    userId: selectedUser.id,
                    start: DateTime(start.year, start.month, start.day),
                    end: DateTime(end.year, end.month, end.day, 23, 59, 59),
                  );
                  if (!mounted || !context.mounted) return;
                  Navigator.pop(context);
                  showModalBottomSheet(
                    context: context,
                    builder: (context) => Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('CSV for ${selectedUser.name}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          Text('Total hours: ${data['totalHours']?.toStringAsFixed(2) ?? '0'} / Target: ${data['targetHours'] ?? '-'}'),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 220,
                            child: SingleChildScrollView(
                              child: Text(localizeCsv(data['csv'] as String), style: const TextStyle(fontFamily: 'monospace')),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              FilledButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('Close'),
                              ),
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
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: () async {
                                  final token = widget.appState.api.token ?? widget.appState.token;
                                  if (token == null) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Missing auth token')));
                                    }
                                    return;
                                  }
                                  final uri = Uri.parse(apiBaseUrl).replace(
                                    path: '/api/export/xlsx',
                                    queryParameters: {
                                      'userId': selectedUser.id,
                                      'start': DateTime(start.year, start.month, start.day).toIso8601String(),
                                      'end': DateTime(end.year, end.month, end.day, 23, 59, 59).toIso8601String(),
                                      'tzOffsetMinutes': '${DateTime.now().timeZoneOffset.inMinutes}',
                                      'token': token,
                                    },
                                  );
                                  final launched = await launchUrl(
                                    uri,
                                    mode: LaunchMode.inAppWebView,
                                    webViewConfiguration: WebViewConfiguration(
                                      headers: {'Authorization': 'Bearer $token'},
                                    ),
                                  );
                                  if (!launched && context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not start download')));
                                  }
                                },
                                child: const Text('Download XLSX'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Export failed')));
                  }
                }
              },
              child: const Text('Export'),
            ),
          ],
        );
      }),
    );
  }
}
