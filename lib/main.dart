import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'activity_view.dart';

const apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.10.10.110:6001');
const deviceId = String.fromEnvironment('DEVICE_ID', defaultValue: 'kiosk-local');
const _storageTokenKey = 'ama_token';
const _storageUserKey = 'ama_user';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = AppState(ApiClient(baseUrl: apiBaseUrl));
  await appState.restoreSession();
  runApp(HrApp(appState: appState));
}

enum UserRole { admin, manager, worker }
enum PunchType { clockIn, clockOut }
enum CorrectionStatus { pending, approved, rejected }

UserRole _roleFromString(String value) {
  return UserRole.values.firstWhere((r) => r.name == value, orElse: () => UserRole.worker);
}

class User {
  User({
    required this.id,
    required this.username,
    required this.name,
    required this.role,
    required this.team,
    required this.active,
    this.targetHours,
  });

  final String id;
  final String username;
  final String name;
  final UserRole role;
  final String? team;
  final bool active;
  final int? targetHours;

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'] as String,
      username: json['username'] as String? ?? '',
      name: json['name'] as String,
      role: _roleFromString(json['role'] as String),
      team: json['team'] as String?,
      active: (json['active'] as bool?) ?? true,
      targetHours: (json['target_hours'] as int?),
    );
  }
}

class Punch {
  Punch({
    required this.id,
    required this.userId,
    required this.timestamp,
    required this.type,
    required this.source,
  });

  final String id;
  final String userId;
  final DateTime timestamp;
  final PunchType type;
  final String source;

  factory Punch.fromJson(Map<String, dynamic> json) {
    return Punch(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      timestamp: DateTime.parse(json['occurred_at'] as String).toLocal(),
      type: (json['type'] as String) == 'clockOut' ? PunchType.clockOut : PunchType.clockIn,
      source: json['source'] as String? ?? 'kiosk',
    );
  }
}

class CorrectionRequest {
  CorrectionRequest({
    required this.id,
    required this.userId,
    required this.note,
    required this.status,
    required this.createdAt,
    this.suggestedIn,
    this.suggestedOut,
    this.actedBy,
    this.actedAt,
  });

  final String id;
  final String userId;
  final String? note;
  final DateTime createdAt;
  final DateTime? suggestedIn;
  final DateTime? suggestedOut;
  final CorrectionStatus status;
  final String? actedBy;
  final DateTime? actedAt;

  factory CorrectionRequest.fromJson(Map<String, dynamic> json) {
    return CorrectionRequest(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      note: json['note'] as String?,
      suggestedIn: json['suggested_in'] != null ? DateTime.parse(json['suggested_in'] as String).toLocal() : null,
      suggestedOut: json['suggested_out'] != null ? DateTime.parse(json['suggested_out'] as String).toLocal() : null,
      status: CorrectionStatus.values.firstWhere(
        (c) => c.name == (json['status'] as String),
        orElse: () => CorrectionStatus.pending,
      ),
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      actedBy: json['acted_by'] as String?,
      actedAt: json['acted_at'] != null ? DateTime.parse(json['acted_at'] as String).toLocal() : null,
    );
  }
}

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

class LoginRequest {
  LoginRequest({
    required this.id,
    required this.userId,
    required this.deviceId,
    required this.status,
    required this.createdAt,
    this.actedBy,
  });

  final String id;
  final String userId;
  final String deviceId;
  final String status;
  final DateTime createdAt;
  final String? actedBy;

  factory LoginRequest.fromJson(Map<String, dynamic> json) {
    return LoginRequest(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      deviceId: json['device_id'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      actedBy: json['acted_by'] as String?,
    );
  }
}

class AuditLog {
  AuditLog({
    required this.id,
    required this.action,
    required this.createdAt,
    this.actorId,
    this.targetId,
    this.targetName,
    this.targetUsername,
    this.actorName,
    this.actorUsername,
    this.meta,
  });

  final String id;
  final String action;
  final DateTime createdAt;
  final String? actorId;
  final String? targetId;
  final String? targetName;
  final String? targetUsername;
  final String? actorName;
  final String? actorUsername;
  final Map<String, dynamic>? meta;

  factory AuditLog.fromJson(Map<String, dynamic> json) {
    return AuditLog(
      id: json['id'] as String,
      action: json['action'] as String,
      createdAt: DateTime.parse(json['created_at'] as String).toLocal(),
      actorId: json['actor_id'] as String?,
      targetId: json['target_id'] as String?,
      targetName: json['target_name'] as String?,
      targetUsername: json['target_username'] as String?,
      actorName: json['actor_name'] as String?,
      actorUsername: json['actor_username'] as String?,
      meta: (json['meta'] as Map?)?.map((k, v) => MapEntry(k as String, v)),
    );
  }
}

class AuthResponse {
  AuthResponse({required this.token, required this.user});
  final String token;
  final User user;
}

class ApiClient {
  ApiClient({required this.baseUrl, http.Client? client}) : _client = client ?? http.Client();

  final String baseUrl;
  final http.Client _client;
  String? token;

  Map<String, String> _headers() {
    return {
      'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };
  }

  List<Map<String, dynamic>> _asMapList(dynamic value) {
    return (value as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<List<User>> fetchPublicUsers() async {
    final res = await _client.get(Uri.parse('$baseUrl/public/users'));
    if (res.statusCode != 200) throw Exception('Failed to load users');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['users']).map(User.fromJson).toList();
  }

  Future<AuthResponse> login(String username, String password, {required String deviceId}) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/auth/login'),
      headers: _headers(),
      body: json.encode({'username': username, 'password': password, 'deviceId': deviceId}),
    );
    if (res.statusCode != 200) {
      final message = res.body.isNotEmpty ? (json.decode(res.body)['error'] as String? ?? 'Login failed') : 'Login failed';
      throw Exception(message);
    }
    final data = json.decode(res.body) as Map<String, dynamic>;
    final user = User.fromJson(data['user'] as Map<String, dynamic>);
    token = data['token'] as String;
    return AuthResponse(token: token!, user: user);
  }

  Future<List<User>> fetchUsers() async {
    final res = await _client.get(Uri.parse('$baseUrl/api/users'), headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to load users');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['users']).map(User.fromJson).toList();
  }

  Future<List<User>> fetchTeam(String? team) async {
    final uri = Uri.parse('$baseUrl/api/team${team != null ? '?team=$team' : ''}');
    final res = await _client.get(uri, headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to load team');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['users']).map(User.fromJson).toList();
  }

  Future<List<Punch>> fetchPunches({String? userId, DateTime? start, DateTime? end}) async {
    final query = <String, String>{};
    if (userId != null) query['userId'] = userId;
    if (start != null && end != null) {
      query['start'] = start.toIso8601String();
      query['end'] = end.toIso8601String();
    }
    final uri = Uri.parse('$baseUrl/api/punches').replace(queryParameters: query.isEmpty ? null : query);
    final res = await _client.get(uri, headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to load punches');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['punches']).map(Punch.fromJson).toList();
  }

  Future<Punch> createPunch({required String targetUserId}) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/punches'),
      headers: _headers(),
      body: json.encode({'targetUserId': targetUserId, 'source': 'kiosk'}),
    );
    if (res.statusCode != 200) throw Exception('Failed to record punch');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return Punch.fromJson(data['punch'] as Map<String, dynamic>);
  }

  Future<List<CorrectionRequest>> fetchCorrections({String? status}) async {
    final uri = Uri.parse('$baseUrl/api/corrections${status != null ? '?status=$status' : ''}');
    final res = await _client.get(uri, headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to load corrections');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['corrections']).map(CorrectionRequest.fromJson).toList();
  }

  Future<CorrectionRequest> createCorrection({
    required String userId,
    required String note,
    DateTime? suggestedIn,
    DateTime? suggestedOut,
  }) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/corrections'),
      headers: _headers(),
      body: json.encode({
        'userId': userId,
        'note': note,
        'suggestedIn': suggestedIn?.toIso8601String(),
        'suggestedOut': suggestedOut?.toIso8601String(),
      }),
    );
    if (res.statusCode != 200) throw Exception('Failed to create correction');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return CorrectionRequest.fromJson(data['correction'] as Map<String, dynamic>);
  }

  Future<void> actOnCorrection({required String correctionId, required String status}) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/corrections/$correctionId/act'),
      headers: _headers(),
      body: json.encode({'status': status}),
    );
    if (res.statusCode != 200) throw Exception('Failed to update correction');
  }

  Future<List<Holiday>> fetchHolidays() async {
    final res = await _client.get(Uri.parse('$baseUrl/api/holidays'), headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to load holidays');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['holidays']).map(Holiday.fromJson).toList();
  }

  Future<Map<String, dynamic>> exportRange({
    required DateTime start,
    required DateTime end,
    required String userId,
  }) async {
    final uri = Uri.parse('$baseUrl/api/export').replace(queryParameters: {
      'userId': userId,
      'start': start.toIso8601String(),
      'end': end.toIso8601String(),
      'tzOffsetMinutes': '${DateTime.now().timeZoneOffset.inMinutes}',
    });
    final res = await _client.get(uri, headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to export CSV');
    return Map<String, dynamic>.from(json.decode(res.body) as Map);
  }

  Future<List<LoginRequest>> fetchLoginRequests({String status = 'pending'}) async {
    final res = await _client.get(Uri.parse('$baseUrl/api/login-requests?status=$status'), headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to load login requests');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['loginRequests']).map(LoginRequest.fromJson).toList();
  }

  Future<List<AuditLog>> fetchAuditLogs({int limit = 200, DateTime? start, DateTime? end}) async {
    final query = <String, String>{'limit': '$limit'};
    if (start != null) query['start'] = start.toIso8601String();
    if (end != null) query['end'] = end.toIso8601String();
    final res = await _client.get(
      Uri.parse('$baseUrl/api/audit').replace(queryParameters: query),
      headers: _headers(),
    );
    if (res.statusCode != 200) throw Exception('Failed to load audit logs');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return _asMapList(data['logs']).map(AuditLog.fromJson).toList();
  }

  Future<void> actOnLoginRequest({required String id, required String status}) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/login-requests/$id/act'),
      headers: _headers(),
      body: json.encode({'status': status}),
    );
    if (res.statusCode != 200) throw Exception('Failed to update login request');
  }

  Future<void> updatePunch({required String id, DateTime? occurredAt, PunchType? type}) async {
    final res = await _client.patch(
      Uri.parse('$baseUrl/api/punches/$id'),
      headers: _headers(),
      body: json.encode({
        if (occurredAt != null) 'occurredAt': occurredAt.toIso8601String(),
        if (type != null) 'type': type.name,
      }),
    );
    if (res.statusCode != 200) {
      final msg = res.body.isNotEmpty ? (json.decode(res.body)['error'] as String? ?? 'Update punch failed') : 'Update punch failed';
      throw Exception(msg);
    }
  }

  Future<Punch> addPunch({
    required String userId,
    required PunchType type,
    required DateTime occurredAt,
  }) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/punches'),
      headers: _headers(),
      body: json.encode({
        'targetUserId': userId,
        'type': type.name,
        'occurredAt': occurredAt.toIso8601String(),
        'source': 'manual',
      }),
    );
    if (res.statusCode != 200) throw Exception('Add punch failed');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return Punch.fromJson(data['punch'] as Map<String, dynamic>);
  }

  Future<void> deletePunch(String id) async {
    final res = await _client.delete(Uri.parse('$baseUrl/api/punches/$id'), headers: _headers());
    if (res.statusCode != 200) throw Exception('Delete punch failed');
  }

  Future<void> createUser({
    required String username,
    required String name,
    required String password,
    required String role,
    String? team,
    int? targetHours,
  }) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/users'),
      headers: _headers(),
      body: json.encode({
        'username': username,
        'name': name,
        'password': password,
        'role': role,
        'team': team,
        'targetHours': targetHours,
      }),
    );
    if (res.statusCode != 200) {
      final msg = res.body.isNotEmpty ? (json.decode(res.body)['error'] as String? ?? 'Create user failed') : 'Create user failed';
      throw Exception(msg);
    }
  }

  Future<void> deleteUser(String id) async {
    final res = await _client.delete(Uri.parse('$baseUrl/api/users/$id'), headers: _headers());
    if (res.statusCode != 200) {
      final msg = res.body.isNotEmpty ? (json.decode(res.body)['error'] as String? ?? 'Delete user failed') : 'Delete user failed';
      throw Exception(msg);
    }
  }

  Future<User> updateUser({
    required String id,
    String? username,
    String? name,
    String? role,
    String? team,
    bool? active,
    int? targetHours,
  }) async {
    final res = await _client.patch(
      Uri.parse('$baseUrl/api/users/$id'),
      headers: _headers(),
      body: json.encode({
        if (username != null) 'username': username,
        if (name != null) 'name': name,
        if (role != null) 'role': role,
        if (team != null) 'team': team,
        if (active != null) 'active': active,
        if (targetHours != null) 'targetHours': targetHours,
      }),
    );
    if (res.statusCode != 200) {
      final msg = res.body.isNotEmpty ? (json.decode(res.body)['error'] as String? ?? 'Update user failed') : 'Update user failed';
      throw Exception(msg);
    }
    final data = json.decode(res.body) as Map<String, dynamic>;
    return User.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> changePassword(String id, String password) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/users/$id/password'),
      headers: _headers(),
      body: json.encode({'password': password}),
    );
    if (res.statusCode != 200) throw Exception('Change password failed');
  }

  Future<void> createHoliday({required String day, required String label}) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/holidays'),
      headers: _headers(),
      body: json.encode({'day': day, 'label': label}),
    );
    if (res.statusCode != 200) {
      final msg = res.body.isNotEmpty ? (json.decode(res.body)['error'] as String? ?? 'Create holiday failed') : 'Create holiday failed';
      throw Exception(msg);
    }
  }

  Future<void> updateHoliday({required String id, String? day, String? label}) async {
    final res = await _client.patch(
      Uri.parse('$baseUrl/api/holidays/$id'),
      headers: _headers(),
      body: json.encode({'day': day, 'label': label}),
    );
    if (res.statusCode != 200) throw Exception('Update holiday failed');
  }

  Future<void> deleteHoliday(String id) async {
    final res = await _client.delete(Uri.parse('$baseUrl/api/holidays/$id'), headers: _headers());
    if (res.statusCode != 200) throw Exception('Delete holiday failed');
  }

  Future<User> fetchMe() async {
    final res = await _client.get(Uri.parse('$baseUrl/api/me'), headers: _headers());
    if (res.statusCode != 200) throw Exception('Failed to load profile');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return User.fromJson(data['user'] as Map<String, dynamic>);
  }

  Future<void> logout() async {
    await _client.post(Uri.parse('$baseUrl/api/auth/logout'), headers: _headers());
    token = null;
  }
}

class AppState extends ChangeNotifier {
  AppState(this.api);

  final ApiClient api;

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

  Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final storedToken = prefs.getString(_storageTokenKey);
    final storedUser = prefs.getString(_storageUserKey);
    if (storedToken == null || storedUser == null) return;
    try {
      _setBusy(true);
      token = storedToken;
      api.token = storedToken;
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
    _setBusy(true);
    try {
      final auth = await api.login(username, password, deviceId: deviceId);
      token = auth.token;
      currentUser = auth.user;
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
    try {
      final punch = await api.createPunch(targetUserId: userId);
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
    await api.updatePunch(
      id: id,
      occurredAt: occurredAt,
      type: type,
    );
    await refreshPunches();
  }

  Future<void> addPunch({required String userId, required PunchType type, required DateTime occurredAt}) async {
    await api.addPunch(userId: userId, type: type, occurredAt: occurredAt);
    await refreshPunches();
  }

  Future<void> deletePunch(String id) async {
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

class HrApp extends StatelessWidget {
  const HrApp({super.key, required this.appState});
  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final user = appState.currentUser;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Local HR Kiosk',
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
            scaffoldBackgroundColor: const Color(0xFFF6F7FB),
            useMaterial3: true,
          ),
          home: user == null ? LoginScreen(appState: appState) : HomeShell(appState: appState, user: user),
        );
      },
    );
  }
}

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
        final when = '${_formatDate(log.createdAt)} ${_formatTime(log.createdAt)}';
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
            final fromStr = from != null ? _formatTimestamp(from.toLocal()) : (value['from']?.toString() ?? '');
            final toStr = to != null ? _formatTimestamp(to.toLocal()) : (value['to']?.toString() ?? '');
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

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 18),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('Local Attendance Login', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text('Enter username and password. Runs on local network only.'),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [BoxShadow(blurRadius: 12, color: Colors.black12)],
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _usernameController,
                      decoration: const InputDecoration(labelText: 'Username', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: widget.appState.busy
                            ? null
                            : () async {
                                final ok = await widget.appState.login(
                                  _usernameController.text.trim(),
                                  _passwordController.text.trim(),
                                );
                                if (!mounted) return;
                                if (!ok) {
                                  final message = widget.appState.error ?? 'Login failed';
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
                                }
                              },
                        child: widget.appState.busy ? const CircularProgressIndicator() : const Text('Login'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (widget.appState.error != null) Padding(padding: const EdgeInsets.all(8), child: Text(widget.appState.error!)),
          ],
        ),
      ),
    );
  }
}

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
        // Include the manager themselves so they can export their own data even if no team members.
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
                      child: Text('Start: ${_formatDate(start)}'),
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
                      child: Text('End: ${_formatDate(end)}'),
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
                              child: Text(_localizeCsv(data['csv'] as String), style: const TextStyle(fontFamily: 'monospace')),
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
                                  await Clipboard.setData(ClipboardData(text: _localizeCsv(data['csv'] as String)));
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
                                      'token': token, // query fallback for browsers that drop headers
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

class _SelfPunchCard extends StatelessWidget {
  const _SelfPunchCard({required this.appState, required this.user});
  final AppState appState;
  final User user;

  @override
  Widget build(BuildContext context) {
    final isIn = appState.isClockedIn(user.id);
    final statusColor = isIn ? Colors.green.shade600 : Colors.orange.shade600;

    return _HeroCard(
      title: isIn ? 'أنت مسجل دخول' : 'أنت مسجل خروج',
      subtitle: 'اليوم',
      color: statusColor,
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: statusColor,
            padding: const EdgeInsets.symmetric(vertical: 18),
          ),
          onPressed: () async {
            final punch = await appState.clock(user.id);
            if (punch != null && context.mounted) {
              final label = punch.type == PunchType.clockIn ? 'تسجيل دخول' : 'تسجيل خروج';
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم $label')));
            }
          },
          child: Text(isIn ? 'تسجيل خروج' : 'تسجيل دخول', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        ),
      ),
    );
  }
}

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
          _SelfPunchCard(appState: appState, user: user),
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
                        ? 'تسجيل دخول في ${_formatTime(last.timestamp)}'
                        : 'تسجيل خروج في ${_formatTime(last.timestamp)}';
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
                child: Text('Start: ${_formatDate(start)}'),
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
                child: Text('End: ${_formatDate(end)}'),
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
                            child: Text(_localizeCsv(data['csv'] as String), style: const TextStyle(fontFamily: 'monospace')),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
                            const SizedBox(width: 8),
                            FilledButton.tonal(
                              onPressed: () async {
                                await Clipboard.setData(ClipboardData(text: _localizeCsv(data['csv'] as String)));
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

Future<void> _reviewCorrectionRequest({
  required BuildContext context,
  required AppState appState,
  required CorrectionRequest correction,
}) async {
  final requester = appState.findUser(correction.userId);
  final suggestion = [
    if (correction.suggestedIn != null) 'In: ${_formatTime(correction.suggestedIn!)}',
    if (correction.suggestedOut != null) 'Out: ${_formatTime(correction.suggestedOut!)}',
  ];
  final noteText = (correction.note ?? '').trim().isNotEmpty ? correction.note!.trim() : 'No note provided';
  final messenger = ScaffoldMessenger.of(context);

  await showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(requester?.name ?? 'Correction request'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(noteText),
          const SizedBox(height: 8),
          Text('Requested ${_formatDate(correction.createdAt)} at ${_formatTime(correction.createdAt)}'),
          if (suggestion.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Suggested: ${suggestion.join(' · ')}'),
          ],
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        TextButton(
          onPressed: () async {
            await appState.actOnCorrection(correctionId: correction.id, status: CorrectionStatus.rejected);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
            messenger.showSnackBar(const SnackBar(content: Text('Correction declined')));
          },
          child: const Text('Decline'),
        ),
        FilledButton(
          onPressed: () async {
            await appState.actOnCorrection(correctionId: correction.id, status: CorrectionStatus.approved);
            if (dialogContext.mounted) Navigator.pop(dialogContext);
            messenger.showSnackBar(const SnackBar(content: Text('Correction approved')));
          },
          child: const Text('Approve'),
        ),
      ],
    ),
  );
}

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
        _SelfPunchCard(appState: appState, user: user),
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
              child: Text(_formatDate(appState.currentDate)),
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
    final label = inNow ? 'IN since ${last != null ? _formatTime(last.timestamp) : '—'}' : 'OUT';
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
                  Text('Edit punches for ${member.name} (${_formatDate(appState.currentDate)})'),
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
                                      items: PunchType.values
                                          .map((t) => DropdownMenuItem(value: t, child: Text(t.name)))
                                          .toList(),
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
                      title: Text('${p.type.name.toUpperCase()} at ${_formatTime(p.timestamp)}'),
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
                              if (newTime != null) {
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
    _reviewCorrectionRequest(context: context, appState: appState, correction: correction);
  }
}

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
                child: Text(_formatDate(appState.currentDate)),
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
                        subtitle: Text('Device: ${r.deviceId} • Requested ${_formatTime(r.createdAt)}'),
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
                      title: Text('${_formatDate(h.day)} · ${h.label}'),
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
                items: UserRole.values
                    .map((r) => DropdownMenuItem(value: r, child: Text(r.name)))
                    .toList(),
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
    final day = TextEditingController(text: _formatDate(holiday.day));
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
                  items: UserRole.values
                      .map((r) => DropdownMenuItem(value: r, child: Text(r.name)))
                      .toList(),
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
          final allowEdits = actor?.role == UserRole.manager ? _isSameDay(selectedDate, DateTime.now()) : true;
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
                  Text('Edit punches for ${member.name} (${_formatDate(selectedDate)})'),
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
                      title: Text('${p.type.name.toUpperCase()} at ${_formatTime(p.timestamp)}'),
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
    _reviewCorrectionRequest(context: context, appState: appState, correction: correction);
  }
}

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
                child: Text(_formatDate(appState.currentDate)),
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
                  subtitle: Text('${_formatDate(p.timestamp)} at ${_formatTime(p.timestamp)}'),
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
                      final since = last != null ? _formatTime(last.timestamp) : '—';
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

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black12)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700))),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.teal.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text('local network'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.title, required this.subtitle, required this.child, required this.color});
  final String title;
  final String subtitle;
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(blurRadius: 14, color: Colors.black26)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white, fontSize: 20)),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(color: Colors.white70)),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

String _formatTime(DateTime time) {
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  final suffix = time.hour >= 12 ? 'pm' : 'am';
  return '$hour:$minute$suffix';
}

String _formatDate(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  return '${time.year}-$month-$day';
}

String _formatTimestamp(DateTime time) {
  final month = time.month.toString().padLeft(2, '0');
  final day = time.day.toString().padLeft(2, '0');
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  final second = time.second.toString().padLeft(2, '0');
  return '${time.year}-$month-$day $hour:$minute:$second';
}

String _localizeCsv(String csv) {
  String convert(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return value;
    final parsed = DateTime.tryParse(trimmed);
    if (parsed != null) {
      final local = parsed.isUtc
          ? parsed.toLocal()
          // Treat unzoned timestamps as UTC coming from the export service.
          : DateTime.utc(parsed.year, parsed.month, parsed.day, parsed.hour, parsed.minute, parsed.second).toLocal();
      return _formatTimestamp(local);
    }
    return value;
  }

  final lines = csv.split('\n');
  return lines
      .map((line) {
        final parts = line.split(',');
        return parts.map(convert).join(',');
      })
      .join('\n');
}

bool _isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}
