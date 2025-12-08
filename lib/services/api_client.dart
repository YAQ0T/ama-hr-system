import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/models.dart';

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

  Future<List<String>> fetchNetworkPolicy() async {
    final res = await _client.get(Uri.parse('$baseUrl/public/network-policy'));
    if (res.statusCode != 200) throw Exception('Failed to load network policy');
    final data = json.decode(res.body) as Map<String, dynamic>;
    final allowed = (data['allowedNetworks'] as List?) ?? const [];
    return allowed.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList();
  }

  Future<List<String>> updateNetworkPolicy(List<String> networks) async {
    final res = await _client.put(
      Uri.parse('$baseUrl/api/network-policy'),
      headers: _headers(),
      body: json.encode({'allowedNetworks': networks}),
    );
    if (res.statusCode != 200) throw Exception('Failed to update network policy');
    final data = json.decode(res.body) as Map<String, dynamic>;
    final allowed = (data['allowedNetworks'] as List?) ?? const [];
    return allowed.map((e) => e.toString()).where((e) => e.trim().isNotEmpty).toList();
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

  Future<Punch> createPunch({required String targetUserId, String? networkName}) async {
    final res = await _client.post(
      Uri.parse('$baseUrl/api/punches'),
      headers: _headers(),
      body: json.encode({'targetUserId': targetUserId, 'source': 'kiosk', 'networkName': networkName}),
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
