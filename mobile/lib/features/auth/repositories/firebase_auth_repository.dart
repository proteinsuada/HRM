import 'package:firebase_auth/firebase_auth.dart';

import '../../../core/access/user_session.dart';
import '../models/demo_login_account.dart';
import 'auth_repository.dart';
import '../../../core/network/hrm_api_client.dart';

/// Identity and permissions come exclusively from Firebase-issued tokens.
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({FirebaseAuth? auth, HrmApiClient? api})
    : _auth = auth,
      _providedApi = api;
  final FirebaseAuth? _auth;
  final HrmApiClient? _providedApi;
  FirebaseAuth get auth => _auth ?? FirebaseAuth.instance;
  late final _api =
      _providedApi ??
      HrmApiClient(tokenProvider: () async => auth.currentUser?.getIdToken());

  @override
  List<DemoLoginAccount> get demoAccounts => const [];

  static String emailForUsername(String username) {
    final value = username.trim().toLowerCase();
    return value.contains('@') ? value : '$value@hrm-datn.internal';
  }

  static UserSession sessionFromClaims({
    required String uid,
    required String? displayName,
    required Map<String, dynamic> claims,
  }) {
    final role = UserRole.values
        .where((r) => r.name == claims['role'])
        .firstOrNull;
    if (claims['active'] != true || role == null) {
      throw const AuthFailure(
        'Tài khoản chưa được doanh nghiệp cấp quyền hoặc đã bị khóa.',
      );
    }
    final name = (displayName?.trim().isNotEmpty ?? false)
        ? displayName!.trim()
        : 'Nhân viên';
    return UserSession(
      userId: uid,
      employeeCode: claims['employeeCode'] as String? ?? '',
      name: name,
      initials: name
          .split(RegExp(r'\s+'))
          .take(2)
          .map((s) => s[0])
          .join()
          .toUpperCase(),
      role: role,
      isAdmin: claims['admin'] == true,
      storeId: claims['storeId'] as String? ?? '',
      storeName: claims['storeName'] as String? ?? '',
      regionId: claims['regionId'] as String? ?? '',
      regionName: claims['regionName'] as String? ?? 'Chưa phân khu vực',
      location: claims['location'] as String? ?? 'Doanh nghiệp',
      managedRegionIds:
          (claims['managedRegionIds'] as List?)?.whereType<String>().toList() ??
          const [],
      schedule: const WorkSchedule(
        type: ScheduleType.fixed,
        label: 'Giờ hành chính',
        hours: '08:00 – 17:00',
        days: 'Thứ 2 – Thứ 6',
      ),
    );
  }

  Future<UserSession> readSession(User user, {bool refresh = false}) async {
    final token = await user.getIdTokenResult(refresh);
    var claims = token.claims ?? <String, dynamic>{};
    if (claims['orgAssigned'] == true) {
      try {
        claims = await _api.request('GET', '/api/me');
      } on ApiFailure catch (e) {
        throw AuthFailure(e.message);
      }
    }
    return sessionFromClaims(
      uid: user.uid,
      displayName: user.displayName,
      claims: claims,
    );
  }

  Future<void> resetPassword(String email) async {
    if (!email.contains('@') ||
        email.toLowerCase().endsWith('@hrm-datn.internal')) {
      throw const AuthFailure(
        'Tài khoản nội bộ không có hộp thư. Vui lòng liên hệ quản trị viên để đặt lại mật khẩu.',
      );
    }
    try {
      await auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (error) {
      if (error.code == 'user-not-found') return;
      throw AuthFailure(messageForCode(error.code));
    }
  }

  Future<void> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    final user = auth.currentUser;
    if (user == null || user.email == null) {
      throw const AuthFailure(
        'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      );
    }
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(
          email: user.email!,
          password: currentPassword,
        ),
      );
      await user.updatePassword(newPassword);
    } on FirebaseAuthException catch (error) {
      if (error.code == 'weak-password') {
        throw const AuthFailure(
          'Mật khẩu mới chưa đáp ứng yêu cầu của hệ thống.',
        );
      }
      throw AuthFailure(messageForCode(error.code));
    }
  }

  @override
  Future<UserSession> signIn({
    required String username,
    required String password,
  }) async {
    try {
      final result = await auth.signInWithEmailAndPassword(
        email: emailForUsername(username),
        password: password,
      );
      try {
        return await readSession(result.user!, refresh: true);
      } catch (_) {
        await auth.signOut();
        rethrow;
      }
    } on FirebaseAuthException catch (error) {
      throw AuthFailure(messageForCode(error.code));
    }
  }

  static String messageForCode(String code) => switch (code) {
    'invalid-credential' ||
    'invalid-login-credentials' ||
    'wrong-password' ||
    'user-not-found' ||
    'invalid-email' => 'Tên đăng nhập hoặc mật khẩu không đúng.',
    'user-disabled' => 'Tài khoản đã bị khóa. Vui lòng liên hệ quản trị viên.',
    'too-many-requests' => 'Bạn đã thử quá nhiều lần. Vui lòng thử lại sau.',
    'network-request-failed' =>
      'Không thể kết nối. Vui lòng kiểm tra mạng và thử lại.',
    'operation-not-allowed' || 'configuration-not-found' =>
      'Dịch vụ đăng nhập chưa được cấu hình. Vui lòng liên hệ quản trị viên.',
    _ => 'Chưa đăng nhập được. Vui lòng thử lại.',
  };
}
