import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/features/auth/models/demo_login_account.dart';
import 'package:hrm_mobile/features/auth/repositories/firebase_auth_repository.dart';
import 'package:hrm_mobile/features/auth/controllers/firebase_session_service.dart';

class TokenStub extends Fake implements IdTokenResult {
  TokenStub(this.values);
  final Map<String, dynamic> values;
  @override
  Map<String, dynamic> get claims => values;
}

class UserStub extends Fake implements User {
  UserStub(this.claims);
  final Map<String, dynamic> claims;
  String? updatedPassword;
  int reauthentications = 0;
  @override
  String get email => 'admin@hrm-datn.internal';
  @override
  Future<UserCredential> reauthenticateWithCredential(
    AuthCredential credential,
  ) async {
    reauthentications++;
    return CredentialStub(this);
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    updatedPassword = newPassword;
  }

  @override
  String get uid => 'firebase-admin-uid';
  @override
  String get displayName => 'Quản trị viên';
  @override
  Future<void> reload() async {}
  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async =>
      TokenStub(claims);
}

class CredentialStub extends Fake implements UserCredential {
  CredentialStub(this.value);
  final User value;
  @override
  User get user => value;
}

class AuthStub extends Fake implements FirebaseAuth {
  String? resetEmail;
  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async {
    resetEmail = email;
  }

  final events = StreamController<User?>.broadcast();
  User? signedUser;
  @override
  User? get currentUser => signedUser;
  @override
  Stream<User?> authStateChanges() => Stream.value(signedUser);
  @override
  Stream<User?> idTokenChanges() => events.stream;
  Map<String, dynamic> claims = {
    'active': true,
    'admin': true,
    'role': 'director',
  };
  String? failureCode;
  String? receivedEmail;
  int signOuts = 0;
  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    receivedEmail = email;
    if (failureCode != null) throw FirebaseAuthException(code: failureCode!);
    return CredentialStub(UserStub(claims));
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    signedUser = null;
    events.add(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(() => Get.reset());

  test(
    'Assigned accounts resolve placement from the backend instead of stale token data',
    () async {
      final auth = AuthStub()
        ..claims = {
          'orgAssigned': true,
          'active': true,
          'role': 'employee',
          'regionId': 'old-region',
        };
      final api = HrmApiClient(
        tokenProvider: () async => 'signed-token',
        client: MockClient((request) async {
          expect(request.url.path, '/api/me');
          return http.Response(
            jsonEncode({
              'active': true,
              'role': 'employee',
              'employeeCode': 'NV000123',
              'regionId': 'new-region',
              'storeId': 'store-1',
              'storeName': 'Store 1',
              'location': 'Store 1',
            }),
            200,
          );
        }),
      );
      final profile = await FirebaseAuthRepository(
        auth: auth,
        api: api,
      ).signIn(username: 'nv001', password: 'test-password');
      expect(profile.regionId, 'new-region');
      expect(profile.storeId, 'store-1');
      expect(profile.employeeCode, 'NV000123');
    },
  );

  test(
    'Rejected current assignment cannot fall back to cached token permissions',
    () async {
      final auth = AuthStub()
        ..claims = {
          'orgAssigned': true,
          'active': true,
          'role': 'regionalManager',
        };
      final api = HrmApiClient(
        tokenProvider: () async => 'signed-token',
        client: MockClient(
          (request) async =>
              http.Response('{"detail":"Assignment denied"}', 403),
        ),
      );
      await expectLater(
        FirebaseAuthRepository(
          auth: auth,
          api: api,
        ).signIn(username: 'manager', password: 'test-password'),
        throwsA(isA<AuthFailure>()),
      );
      expect(auth.signOuts, 1);
    },
  );

  test(
    'Password reset rejects internal usernames and sends only to a real mailbox',
    () async {
      final auth = AuthStub();
      final repository = FirebaseAuthRepository(auth: auth);
      await expectLater(
        repository.resetPassword('admin'),
        throwsA(isA<AuthFailure>()),
      );
      await expectLater(
        repository.resetPassword('admin@hrm-datn.internal'),
        throwsA(isA<AuthFailure>()),
      );
      expect(auth.resetEmail, isNull);
      await repository.resetPassword('employee@example.com');
      expect(auth.resetEmail, 'employee@example.com');
    },
  );

  test(
    'Password change reauthenticates the current Firebase identity',
    () async {
      final user = UserStub({'active': true, 'role': 'director'});
      final auth = AuthStub()..signedUser = user;
      await FirebaseAuthRepository(
        auth: auth,
      ).changePassword('old-test-password', 'new-test-password');
      expect(user.reauthentications, 1);
      expect(user.updatedPassword, 'new-test-password');
    },
  );

  test(
    'Startup restores an existing Firebase session with server-issued permissions',
    () async {
      final auth = AuthStub();
      auth.signedUser = UserStub(auth.claims);
      final session = SessionService(
        onSignOut: auth.signOut,
        allowUserSwitch: false,
      );
      final coordinator = FirebaseSessionService(
        FirebaseAuthRepository(auth: auth),
        session,
      );
      await coordinator.restore();
      expect(session.isAuthenticated, isTrue);
      expect(session.current.value!.isAdmin, isTrue);
      auth.events.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(session.isAuthenticated, isFalse);
      coordinator.onClose();
      await auth.events.close();
    },
  );

  test(
    'Startup rejects cached identities without employee authorization',
    () async {
      final auth = AuthStub()..signedUser = UserStub({});
      final session = SessionService(onSignOut: auth.signOut);
      final coordinator = FirebaseSessionService(
        FirebaseAuthRepository(auth: auth),
        session,
      );
      await coordinator.restore();
      expect(session.isAuthenticated, isFalse);
      expect(auth.signOuts, 1);
      coordinator.onClose();
      await auth.events.close();
    },
  );

  test(
    'Admin username uses Firebase identity and trusted admin claims',
    () async {
      final auth = AuthStub();
      final repository = FirebaseAuthRepository(auth: auth);
      final user = await repository.signIn(
        username: ' ADMIN ',
        password: 'test-password',
      );
      expect(auth.receivedEmail, 'admin@hrm-datn.internal');
      expect(user.userId, 'firebase-admin-uid');
      expect(user.role, UserRole.director);
      expect(user.isAdmin, isTrue);
      expect(repository.demoAccounts, isEmpty);
    },
  );

  for (final claims in <Map<String, dynamic>>[
    {},
    {'role': 'director'},
    {'active': false, 'role': 'director'},
    {'active': true, 'role': 'unknown', 'admin': true},
  ]) {
    test('Unprovisioned or inactive identity cannot enter: $claims', () async {
      final auth = AuthStub()..claims = claims;
      await expectLater(
        FirebaseAuthRepository(
          auth: auth,
        ).signIn(username: 'admin', password: 'test-password'),
        throwsA(isA<AuthFailure>()),
      );
      expect(auth.signOuts, 1);
    });
  }

  test(
    'Employee is not granted administrator privileges by username',
    () async {
      final auth = AuthStub()..claims = {'active': true, 'role': 'employee'};
      final user = await FirebaseAuthRepository(
        auth: auth,
      ).signIn(username: 'admin', password: 'test-password');
      expect(user.role, UserRole.employee);
      expect(user.isAdmin, isFalse);
    },
  );

  for (final code in [
    'invalid-credential',
    'user-disabled',
    'network-request-failed',
    'too-many-requests',
  ]) {
    test('Firebase error $code is a recoverable login failure', () async {
      final auth = AuthStub()..failureCode = code;
      await expectLater(
        FirebaseAuthRepository(
          auth: auth,
        ).signIn(username: 'admin', password: 'test-password'),
        throwsA(
          isA<AuthFailure>().having(
            (e) => e.message,
            'message',
            FirebaseAuthRepository.messageForCode(code),
          ),
        ),
      );
    });
  }

  test(
    'Logout clears local access and signs out persistent identity',
    () async {
      var called = false;
      final session = SessionService(
        initial: DemoAccounts.director,
        allowUserSwitch: false,
        onSignOut: () async {
          called = true;
        },
      );
      expect(() => session.switchUser(DemoAccounts.employee), throwsStateError);
      await session.signOut();
      expect(session.isAuthenticated, isFalse);
      expect(called, isTrue);
    },
  );
}
