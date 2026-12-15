import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../app/app_routes.dart';
import '../../../core/access/user_session.dart';
import '../models/demo_login_account.dart';
import '../repositories/auth_repository.dart';
import '../repositories/firebase_auth_repository.dart';

class ChangePasswordView extends StatefulWidget {
  const ChangePasswordView({super.key});
  @override
  State<ChangePasswordView> createState() => _ChangePasswordViewState();
}

class _ChangePasswordViewState extends State<ChangePasswordView> {
  final _form = GlobalKey<FormState>();
  final _old = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _old.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repository = Get.find<AuthRepository>();
      if (repository is! FirebaseAuthRepository) {
        throw const AuthFailure('Chức năng cần tài khoản Firebase.');
      }
      await repository.changePassword(_old.text, _next.text);
      await Get.find<SessionService>().signOut();
      if (!mounted) return;
      Get.offAllNamed(AppRoutes.login);
      Get.snackbar('Đã đổi mật khẩu', 'Vui lòng đăng nhập bằng mật khẩu mới.');
    } on AuthFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa đổi được mật khẩu. Vui lòng thử lại.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Đổi mật khẩu')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final entry in [
                    (_old, 'Mật khẩu hiện tại'),
                    (_next, 'Mật khẩu mới'),
                    (_confirm, 'Nhập lại mật khẩu mới'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: TextFormField(
                        controller: entry.$1,
                        obscureText: true,
                        enabled: !_busy,
                        decoration: InputDecoration(labelText: entry.$2),
                        validator: (value) {
                          if (value == null || value.isEmpty) {
                            return 'Vui lòng nhập ${entry.$2.toLowerCase()}.';
                          }
                          if (entry.$1 == _next && value.length < 6) {
                            return 'Mật khẩu cần ít nhất 6 ký tự.';
                          }
                          if (entry.$1 == _next && value == _old.text) {
                            return 'Mật khẩu mới phải khác mật khẩu hiện tại.';
                          }
                          if (entry.$1 == _confirm && value != _next.text) {
                            return 'Mật khẩu nhập lại chưa khớp.';
                          }
                          return null;
                        },
                      ),
                    ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: _busy ? null : _save,
                    child: Text(_busy ? 'Đang lưu…' : 'Lưu mật khẩu'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
