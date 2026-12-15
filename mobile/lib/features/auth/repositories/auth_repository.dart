import '../../../core/access/user_session.dart';
import '../models/demo_login_account.dart';

abstract class AuthRepository {
  List<DemoLoginAccount> get demoAccounts;
  Future<UserSession> signIn({
    required String username,
    required String password,
  });
}

class MockAuthRepository implements AuthRepository {
  MockAuthRepository({this.delay = const Duration(milliseconds: 600)});
  final Duration delay;
  @override
  List<DemoLoginAccount> get demoAccounts => const [
    DemoLoginAccount(
      username: 'nhanvien',
      password: 'Demo@123',
      user: DemoAccounts.employee,
    ),
    DemoLoginAccount(
      username: 'quanly',
      password: 'Demo@123',
      user: DemoAccounts.manager,
    ),
    DemoLoginAccount(
      username: 'giamdoc',
      password: 'Demo@123',
      user: DemoAccounts.director,
    ),
  ];

  @override
  Future<UserSession> signIn({
    required String username,
    required String password,
  }) async {
    await Future<void>.delayed(delay);
    final normalized = username.trim().toLowerCase();
    for (final account in demoAccounts) {
      if (account.username == normalized && account.password == password) {
        return account.user;
      }
    }
    throw const AuthFailure('Tên đăng nhập hoặc mật khẩu không đúng.');
  }
}
