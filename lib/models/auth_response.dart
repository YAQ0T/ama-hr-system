import 'user.dart';

class AuthResponse {
  AuthResponse({required this.token, required this.user});
  final String token;
  final User user;
}
