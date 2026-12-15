import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../app/app_routes.dart';
import '../../../core/access/user_session.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../controllers/login_controller.dart';
import '../models/demo_login_account.dart';
import '../repositories/firebase_auth_repository.dart';

class LoginView extends StatefulWidget {
  const LoginView({super.key});
  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  late final controller = Get.find<LoginController>();
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _fillAccount(DemoLoginAccount account) {
    if (controller.busy.value) return;
    _username.text = account.username;
    _password.text = account.password;
    controller.error.value = null;
    FocusScope.of(context).unfocus();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    final success = await controller.login(
      username: _username.text,
      password: _password.text,
    );
    if (!mounted || !success) return;
    _password.clear();
    Get.offAllNamed(AppRoutes.home);
  }

  Future<void> _resetPassword() async {
    final repository = controller.repository;
    if (repository is! FirebaseAuthRepository) return;
    final input = TextEditingController(text: _username.text);
    var busy = false;
    String? message;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) => PopScope(
          canPop: !busy,
          child: AlertDialog(
            title: const Text('Quên mật khẩu'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Nhập email được doanh nghiệp cấp. Với tài khoản chỉ có tên đăng nhập, vui lòng liên hệ quản trị viên.',
                ),
                TextField(
                  controller: input,
                  enabled: !busy,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email hoặc tên đăng nhập',
                  ),
                ),
                if (message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(message!),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(dialogContext),
                child: const Text('Đóng'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        update(() {
                          busy = true;
                          message = null;
                        });
                        String result;
                        try {
                          await repository.resetPassword(input.text.trim());
                          result =
                              'Nếu email có tài khoản, bạn sẽ nhận được liên kết đặt lại mật khẩu.';
                        } on AuthFailure catch (error) {
                          result = error.message;
                        } catch (_) {
                          result = 'Chưa gửi được yêu cầu. Vui lòng thử lại.';
                        }
                        if (dialogContext.mounted) {
                          update(() {
                            busy = false;
                            message = result;
                          });
                        }
                      },
                child: Text(busy ? 'Đang gửi…' : 'Gửi yêu cầu'),
              ),
            ],
          ),
        ),
      ),
    );
    // The dialog's exit transition can still reference its controller.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    input.dispose();
  }

  @override
  Widget build(BuildContext context) => Obx(
    () => PopScope(
      canPop: !controller.busy.value,
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              key: const Key('login-scroll'),
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - AppSpacing.xl * 2).clamp(
                    0,
                    double.infinity,
                  ),
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 16,
                          runSpacing: 12,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: AppColors.primary,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: const Icon(
                                    Icons.grid_view_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Text(
                                  'HRM',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.6,
                                  ),
                                ),
                              ],
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.blueSoft,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'NỘI BỘ',
                                style: TextStyle(
                                  color: AppColors.primary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 1,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xxl),
                        Text(
                          'Chào mừng trở lại',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        const Text(
                          'Đăng nhập để bắt đầu ngày làm việc của bạn.',
                          style: TextStyle(color: AppColors.muted),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        AppCard(
                          padding: const EdgeInsets.all(AppSpacing.xl),
                          child: AutofillGroup(
                            child: Form(
                              key: _formKey,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Đăng nhập',
                                    style: Theme.of(
                                      context,
                                    ).textTheme.titleLarge,
                                  ),
                                  const SizedBox(height: AppSpacing.xl),
                                  TextFormField(
                                    key: const Key('login-username'),
                                    controller: _username,
                                    enabled: !controller.busy.value,
                                    autofillHints: const [
                                      AutofillHints.username,
                                    ],
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    textCapitalization: TextCapitalization.none,
                                    textInputAction: TextInputAction.next,
                                    decoration: InputDecoration(
                                      labelText: 'Tên đăng nhập',
                                      prefixIcon: const Icon(
                                        Icons.person_outline_rounded,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      errorMaxLines: 3,
                                    ),
                                    validator: controller.validateUsername,
                                  ),
                                  const SizedBox(height: AppSpacing.lg),
                                  TextFormField(
                                    key: const Key('login-password'),
                                    controller: _password,
                                    enabled: !controller.busy.value,
                                    autofillHints: const [
                                      AutofillHints.password,
                                    ],
                                    obscureText:
                                        controller.obscurePassword.value,
                                    autocorrect: false,
                                    enableSuggestions: false,
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) {
                                      if (!controller.busy.value) _submit();
                                    },
                                    decoration: InputDecoration(
                                      labelText: 'Mật khẩu',
                                      prefixIcon: const Icon(
                                        Icons.lock_outline_rounded,
                                      ),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      errorMaxLines: 3,
                                      suffixIcon: IconButton(
                                        tooltip:
                                            controller.obscurePassword.value
                                            ? 'Hiện mật khẩu'
                                            : 'Ẩn mật khẩu',
                                        onPressed: controller.busy.value
                                            ? null
                                            : () => controller.obscurePassword
                                                  .toggle(),
                                        icon: Icon(
                                          controller.obscurePassword.value
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                        ),
                                      ),
                                    ),
                                    validator: controller.validatePassword,
                                  ),
                                  if (controller.error.value != null)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        top: AppSpacing.lg,
                                      ),
                                      child: Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          controller.error.value!,
                                          style: TextStyle(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.error,
                                          ),
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: AppSpacing.xl),
                                  FilledButton.icon(
                                    key: const Key('login-submit'),
                                    onPressed: controller.busy.value
                                        ? null
                                        : _submit,
                                    icon: controller.busy.value
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.arrow_forward_rounded,
                                          ),
                                    label: Text(
                                      controller.busy.value
                                          ? 'Đang đăng nhập…'
                                          : 'Đăng nhập',
                                    ),
                                  ),
                                  if (controller.repository
                                      is FirebaseAuthRepository)
                                    TextButton(
                                      onPressed: controller.busy.value
                                          ? null
                                          : _resetPassword,
                                      child: const Text('Quên mật khẩu?'),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (controller.demoAccounts.isNotEmpty) ...[
                          const SizedBox(height: AppSpacing.xl),
                          Text(
                            'Tài khoản dùng thử',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          const Text(
                            'Chọn tài khoản để điền thông tin đăng nhập demo.',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          AppCard(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              children: [
                                for (final account in controller.demoAccounts)
                                  ListTile(
                                    key: Key('demo-login-${account.username}'),
                                    enabled: !controller.busy.value,
                                    leading: const Icon(
                                      Icons.badge_outlined,
                                      color: AppColors.primary,
                                    ),
                                    title: Text(
                                      account.user.role.label,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${account.username} • ${account.password}',
                                      style: Theme.of(
                                        context,
                                      ).textTheme.bodySmall,
                                    ),
                                    trailing: const Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: AppColors.muted,
                                    ),
                                    onTap: () => _fillAccount(account),
                                  ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.xl),
                        const Text(
                          'Tài khoản do doanh nghiệp cấp. Liên hệ quản trị viên nếu cần hỗ trợ.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
