import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../models/models.dart';
import '../services/api_client.dart';
import '../utils/network_policy.dart';

const _storageTokenKey = 'ama_token';
const _storageUserKey = 'ama_user';
const _networkStorageKey = 'ama_allowed_networks';

final List<String> _envAllowedNetworks = parseAllowedNetworks(allowedNetworksEnv);

class AppState extends ChangeNotifier {
  AppState(this.api);

  final ApiClient api;
  final NetworkInfo _networkInfo = NetworkInfo();
  List<String> allowedNetworks = List.from(_envAllowedNetworks);
  DateTime? _lastNetworkPolicySync;
  String? _lastVerifiedNetwork;

  bool busy = false;
  String? error;
  User? currentUser;
  String? token;
  DateTime currentDate = DateTime.now();

  List<User> users = [];
  List<Punch> punches = [];
  List<CorrectionRequest> corrections = [];
  List<Holiday> holidays = [];
  List<LoginRequest> loginRequests = [];
  List<AuditLog> auditLogs = [];

  Future<void> loadNetworkPolicy() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getStringList(_networkStorageKey);
    allowedNetworks = stored ?? List.from(_envAllowedNetworks);
    await _refreshNetworkPolicyFromServer(force: true);
    notifyListeners();
  }

  Future<void> updateAllowedNetworks(List<String> networks) async {
    try {
      final updated = await api.updateNetworkPolicy(networks);
      allowedNetworks = updated;
      _lastNetworkPolicySync = DateTime.now();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_networkStorageKey, updated);
      notifyListeners();
    } catch (e) {
      error = e.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final storedToken = prefs.getString(_storageTokenKey);
    final storedUser = prefs.getString(_storageUserKey);
    if (storedToken == null || storedUser == null) return;
    try {
      _setBusy(true);
      token = storedToken;
      api.token = storedToken;
      await _refreshNetworkPolicyFromServer(force: true);
      final networkOk = await _ensureAllowedNetwork();
      if (!networkOk) {
        await _clearStoredSession();
        return;
      }
      final user = await api.fetchMe();
      currentUser = user;
      await refreshAll();
    } catch (_) {
      await _clearStoredSession();
    } finally {
      _setBusy(false);
    }
  }

  Future<bool> login(String username, String password) async {
    error = null;
    _setBusy(true);
    try {
      final auth = await api.login(username, password, deviceId: deviceId);
      token = auth.token;
      currentUser = auth.user;
      final networkOk = auth.user.role == UserRole.admin ? true : await _ensureAllowedNetwork();
      if (!networkOk) {
        await _clearStoredSession();
        _setBusy(false);
        return false;
      }
      await _persistSession(auth.user, auth.token);
      await refreshAll();
      _setBusy(false);
      return true;
    } catch (e) {
      error = e.toString().replaceFirst('Exception: ', '');
      _setBusy(false);
      return false;
    }
  }

  Future<bool> _ensureAllowedNetwork() async {
    if (currentUser?.role == UserRole.admin) return true;
    await _refreshNetworkPolicyFromServer();
    if (allowedNetworks.isEmpty) return true;
    final hasPermission = await _ensureNetworkPermission();
    if (!hasPermission) return false;
    try {
      final ssid = await _networkInfo.getWifiName();
      final normalized = ssid?.replaceAll('"', '').trim();
      debugPrint('[network] ssid=$ssid normalized=$normalized allowed=$allowedNetworks');
      if (normalized == null || normalized.isEmpty) {
        error = 'Connect to an approved company Wi-Fi network to login.';
        _lastVerifiedNetwork = null;
        return false;
      }
      final isAllowed = allowedNetworks.any((network) => network.toLowerCase() == normalized.toLowerCase());
      if (!isAllowed) {
        error = 'Login allowed only on approved networks (${allowedNetworks.join(', ')}). Current: $normalized';
        _lastVerifiedNetwork = null;
        return false;
      }
      _lastVerifiedNetwork = normalized;
      return true;
    } catch (e, st) {
      debugPrint('[network] ssid lookup failed: $e\n$st');
      error = 'Could not verify network. Check Wi-Fi connection and permissions.';
      _lastVerifiedNetwork = null;
      return false;
    }
  }

  Future<bool> _ensureNetworkPermission() async {
    final needsNearbyWifi = Platform.isAndroid && _androidMajorVersion() >= 13;

    final locationStatuses = await Future.wait([
      _requestPermission(Permission.locationWhenInUse),
      _requestPermission(Permission.location),
    ]);
    final locationGranted = locationStatuses.any((s) => s.isGranted || s.isLimited);
    final locationPermanentlyDenied = locationStatuses.any((s) => s.isPermanentlyDenied);

    PermissionStatus? nearbyStatus;
    if (needsNearbyWifi) {
      nearbyStatus = await _requestPermission(Permission.nearbyWifiDevices);
    }
    debugPrint('[network] permissions location=$locationStatuses nearby=$nearbyStatus needsNearby=$needsNearbyWifi');
    final nearbyGranted = nearbyStatus != null && (nearbyStatus.isGranted || nearbyStatus.isLimited);
    final nearbyPermanentlyDenied = nearbyStatus != null && nearbyStatus.isPermanentlyDenied;

    if (needsNearbyWifi && !nearbyGranted) {
      error = 'Allow Wi-Fi permission to verify the network for login.';
      if (nearbyPermanentlyDenied) {
        unawaited(openAppSettings());
      }
      return false;
    }

    if (!locationGranted && !nearbyGranted) {
      error = 'Allow location permission to verify the Wi-Fi network for login.';
      if (locationPermanentlyDenied) {
        unawaited(openAppSettings());
      }
      return false;
    }
    return true;
  }

  Future<void> _refreshNetworkPolicyFromServer({bool force = false}) async {
    final now = DateTime.now();
    if (!force && _lastNetworkPolicySync != null && now.difference(_lastNetworkPolicySync!) < const Duration(minutes: 5)) {
      return;
    }
    try {
      final remote = await api.fetchNetworkPolicy();
      allowedNetworks = remote;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_networkStorageKey, remote);
      _lastNetworkPolicySync = now;
      notifyListeners();
    } catch (_) {
      // Ignore and keep existing policy if server fetch fails.
    }
  }

  Future<PermissionStatus> _requestPermission(Permission permission) async {
    var status = await permission.status;
    if (status.isDenied || status.isRestricted) {
      status = await permission.request();
    }
    return status;
  }

  int _androidMajorVersion() {
    if (!Platform.isAndroid) return 0;
    final match = RegExp(r'Android\s+(\d+)').firstMatch(Platform.operatingSystemVersion);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }

  Future<void> refreshAll() async {
    if (token == null) return;
    _setBusy(true);
    try {
      List<User> fetchedUsers = [];
      if (currentUser?.role == UserRole.admin) {
        fetchedUsers = await api.fetchUsers();
      } else if (currentUser?.role == UserRole.manager) {
        final team = await api.fetchTeam(currentUser!.team);
        final merged = [...team];
        if (!merged.any((u) => u.id == currentUser!.id)) merged.add(currentUser!);
        fetchedUsers = merged;
      } else if (currentUser != null) {
        fetchedUsers = [currentUser!];
      }

      final start = DateTime(currentDate.year, currentDate.month, currentDate.day);
      final end = start.add(const Duration(days: 1));
      final futures = [
        api.fetchPunches(start: start, end: end),
        api.fetchCorrections(),
        api.fetchHolidays(),
        if (currentUser?.role == UserRole.admin) api.fetchLoginRequests(),
        if (currentUser?.role == UserRole.admin) api.fetchAuditLogs(limit: 500, start: start, end: end),
      ];
      final results = await Future.wait(futures);

      users = fetchedUsers;
      punches = results[0] as List<Punch>;
      corrections = results[1] as List<CorrectionRequest>;
      holidays = results[2] as List<Holiday>;
      if (currentUser?.role == UserRole.admin && results.length > 3) {
        loginRequests = results[3] as List<LoginRequest>;
      }
      if (currentUser?.role == UserRole.admin && results.length > 4) {
        auditLogs = results[4] as List<AuditLog>;
      }
    } catch (e) {
      error = 'Refresh failed';
    } finally {
      _setBusy(false);
    }
  }

  Future<void> refreshPunches() async {
    final start = DateTime(currentDate.year, currentDate.month, currentDate.day);
    final end = start.add(const Duration(days: 1));
    punches = await api.fetchPunches(start: start, end: end);
    notifyListeners();
  }

  Future<Punch?> clock(String userId) async {
    final allowed = await _ensureAllowedNetwork();
    if (!allowed) {
      notifyListeners();
      return null;
    }
    try {
      final punch = await api.createPunch(targetUserId: userId, networkName: _lastVerifiedNetwork);
      await refreshPunches();
      return punch;
    } catch (e) {
      error = 'Failed to punch';
      notifyListeners();
      return null;
    }
  }

  Future<CorrectionRequest?> requestCorrection({
    required String userId,
    required String note,
    DateTime? suggestedIn,
    DateTime? suggestedOut,
  }) async {
    try {
      final correction = await api.createCorrection(
        userId: userId,
        note: note,
        suggestedIn: suggestedIn,
        suggestedOut: suggestedOut,
      );
      corrections = await api.fetchCorrections();
      notifyListeners();
      return correction;
    } catch (e) {
      error = 'Failed to request correction';
      notifyListeners();
      return null;
    }
  }

  Future<void> actOnCorrection({required String correctionId, required CorrectionStatus status}) async {
    await api.actOnCorrection(correctionId: correctionId, status: status.name);
    corrections = await api.fetchCorrections();
    notifyListeners();
  }

  Future<void> actOnLoginRequest({required String id, required String status}) async {
    await api.actOnLoginRequest(id: id, status: status);
    if (currentUser?.role == UserRole.admin) {
      loginRequests = await api.fetchLoginRequests();
      notifyListeners();
    }
  }

  Future<List<AuditLog>> loadAuditLogs({int limit = 200, DateTime? start, DateTime? end}) {
    return api.fetchAuditLogs(limit: limit, start: start, end: end);
  }

  Future<void> updatePunch({required String id, DateTime? occurredAt, PunchType? type}) async {
    final allowed = await _ensureAllowedNetwork();
    if (!allowed) {
      notifyListeners();
      return;
    }
    await api.updatePunch(
      id: id,
      occurredAt: occurredAt,
      type: type,
    );
    await refreshPunches();
  }

  Future<void> addPunch({required String userId, required PunchType type, required DateTime occurredAt}) async {
    final allowed = await _ensureAllowedNetwork();
    if (!allowed) {
      notifyListeners();
      return;
    }
    await api.addPunch(userId: userId, type: type, occurredAt: occurredAt);
    await refreshPunches();
  }

  Future<void> deletePunch(String id) async {
    final allowed = await _ensureAllowedNetwork();
    if (!allowed) {
      notifyListeners();
      return;
    }
    await api.deletePunch(id);
    await refreshPunches();
  }

  Future<Map<String, dynamic>> exportForUser({
    required String userId,
    required DateTime start,
    required DateTime end,
  }) async {
    return api.exportRange(start: start, end: end, userId: userId);
  }

  Future<void> addUser({
    required String username,
    required String name,
    required String password,
    required UserRole role,
    String? team,
    int? targetHours,
  }) async {
    await api.createUser(
      username: username,
      name: name,
      password: password,
      role: role.name,
      team: team,
      targetHours: targetHours,
    );
    await refreshAll();
  }

  Future<User?> updateUser({
    required String id,
    String? username,
    String? name,
    UserRole? role,
    String? team,
    bool? active,
    int? targetHours,
  }) async {
    try {
      final updated = await api.updateUser(
        id: id,
        username: username,
        name: name,
        role: role?.name,
        team: team,
        active: active,
        targetHours: targetHours,
      );
      final idx = users.indexWhere((u) => u.id == id);
      if (idx != -1) {
        users[idx] = updated;
      } else {
        users.add(updated);
      }
      notifyListeners();
      return updated;
    } catch (e) {
      error = 'Failed to update user';
      notifyListeners();
      return null;
    }
  }

  Future<void> addHoliday({required String day, required String label}) async {
    await api.createHoliday(day: day, label: label);
    holidays = await api.fetchHolidays();
    notifyListeners();
  }

  Future<void> editHoliday({required String id, String? day, String? label}) async {
    await api.updateHoliday(id: id, day: day, label: label);
    holidays = await api.fetchHolidays();
    notifyListeners();
  }

  Future<void> removeHoliday(String id) async {
    await api.deleteHoliday(id);
    holidays = await api.fetchHolidays();
    notifyListeners();
  }

  Future<void> removeUser(String id) async {
    await api.deleteUser(id);
    await refreshAll();
  }

  Future<void> changeUserPassword(String id, String password) async {
    await api.changePassword(id, password);
  }

  List<User> teamMembersFor(User user) {
    if (user.role == UserRole.admin) return users;
    return users.where((u) => u.team == user.team && u.id != user.id).toList();
  }

  User? findUser(String id) {
    try {
      return users.firstWhere((u) => u.id == id);
    } catch (_) {
      return null;
    }
  }

  Punch? lastPunch(String userId) {
    final filtered = punches.where((p) => p.userId == userId).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return filtered.isNotEmpty ? filtered.first : null;
  }

  bool isClockedIn(String userId) {
    final last = lastPunch(userId);
    return last?.type == PunchType.clockIn;
  }

  List<Punch> punchesForUser(String userId) {
    return punches.where((p) => p.userId == userId).toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
  }

  List<CorrectionRequest> pendingCorrectionsForTeam(User user) {
    final team = user.role == UserRole.admin ? null : user.team;
    return corrections.where((c) {
      final target = findUser(c.userId);
      final sameTeam = team == null || target?.team == team;
      return c.status == CorrectionStatus.pending && sameTeam;
    }).toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  void logout() {
    api.logout().catchError((_) {});
    token = null;
    currentUser = null;
    users = [];
    punches = [];
    corrections = [];
    holidays = [];
    loginRequests = [];
    _clearStoredSession();
    notifyListeners();
  }

  void setDate(DateTime date) {
    currentDate = DateTime(date.year, date.month, date.day);
    refreshAll();
  }

  void _setBusy(bool value) {
    if (busy == value) return;
    busy = value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Defer to avoid setState during build.
      if (hasListeners) notifyListeners();
    });
  }

  Future<void> _persistSession(User user, String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageTokenKey, token);
    await prefs.setString(_storageUserKey, json.encode({
      'id': user.id,
      'username': user.username,
      'name': user.name,
      'role': user.role.name,
      'team': user.team,
      'active': user.active,
      'target_hours': user.targetHours,
    }));
  }

  Future<void> _clearStoredSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageTokenKey);
    await prefs.remove(_storageUserKey);
  }
}
