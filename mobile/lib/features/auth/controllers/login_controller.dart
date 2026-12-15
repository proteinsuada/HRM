import 'package:get/get.dart';
import '../../../core/access/user_session.dart';
import '../models/demo_login_account.dart';
import '../repositories/auth_repository.dart';

class LoginController extends GetxController {
  LoginController(this.repository, this.session);
  final AuthRepository repository;
  final SessionService session;
  final busy = false.obs;
  final obscurePassword = true.obs;
  final error = RxnString();
  List<DemoLoginAccount> get demoAccounts => repository.demoAccounts;

  String? validateUsername(String? value) =>
      value == null || value.trim().isEmpty
      ? 'Vui lòng nhập tên đăng nhập.'
      : null;
  String? validatePassword(String? value) =>
      value == null || value.isEmpty ? 'Vui lòng nhập mật khẩu.' : null;

  Future<bool> login({
    required String username,
    required String password,
  }) async {
    if (busy.value) return false;
    error.value = null;
    if (validateUsername(username) != null ||
        validatePassword(password) != null) {
      error.value = 'Vui lòng nhập tên đăng nhập và mật khẩu.';
      return false;
    }
    final revision = session.revision;
    busy.value = true;
    try {
      final user = await repository.signIn(
        username: username,
        password: password,
      );
      if (isClosed) return false;
      if (session.revision != revision) {
        error.value = 'Phiên đăng nhập đã thay đổi. Vui lòng thử lại.';
        return false;
      }
      session.signIn(user);
      return true;
    } on AuthFailure catch (failure) {
      if (!isClosed) error.value = failure.message;
      return false;
    } catch (_) {
      if (!isClosed) error.value = 'Chưa đăng nhập được. Vui lòng thử lại.';
      return false;
    } finally {
      if (!isClosed) busy.value = false;
    }
  }
}
