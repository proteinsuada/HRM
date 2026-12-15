import '../../../core/access/user_session.dart';

/// Public fictional credentials used only by the demo repository.
class DemoLoginAccount {
  const DemoLoginAccount({
    required this.username,
    required this.password,
    required this.user,
  });
  final String username;
  final String password;
  final UserSession user;
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
}
