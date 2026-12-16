import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hrm_mobile/core/access/user_session.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/notifications/controllers/notification_service.dart';
import 'package:hrm_mobile/features/notifications/repositories/notification_repository.dart';

class PushStub implements FirebaseMessaging {
  final registered = StreamController<String>.broadcast(sync: true);
  AuthorizationStatus permission = AuthorizationStatus.notDetermined;
  String fid = 'firebase-installation-01';
  int registrations = 0, removals = 0, prompts = 0;
  NotificationSettings get settings => NotificationSettings(
    authorizationStatus: permission,
    alert: AppleNotificationSetting.enabled,
    announcement: AppleNotificationSetting.disabled,
    badge: AppleNotificationSetting.enabled,
    carPlay: AppleNotificationSetting.disabled,
    lockScreen: AppleNotificationSetting.enabled,
    notificationCenter: AppleNotificationSetting.enabled,
    showPreviews: AppleShowPreviewSetting.always,
    timeSensitive: AppleNotificationSetting.disabled,
    criticalAlert: AppleNotificationSetting.disabled,
    sound: AppleNotificationSetting.enabled,
    providesAppNotificationSettings: AppleNotificationSetting.disabled,
  );
  @override
  Future<NotificationSettings> getNotificationSettings() async => settings;
  @override
  Stream<String> get onRegistered => registered.stream;
  @override
  Future<RemoteMessage?> getInitialMessage() async => null;
  @override
  Future<void> register({
    String? vapidKey,
    String? serviceWorkerScriptPath,
  }) async {
    registrations++;
    registered.add(fid);
  }

  @override
  Future<void> unregister() async {
    removals++;
  }

  @override
  Future<void> setAutoInitEnabled(bool enabled) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #requestPermission) {
      prompts++;
      permission = AuthorizationStatus.authorized;
      return Future<NotificationSettings>.value(settings);
    }
    return super.noSuchMethod(invocation);
  }
}

class NotificationStub extends NotificationRepository {
  final registrations = <String>[], removals = <String>[];
  bool fail = false;
  Completer<NotificationInbox>? delayed;
  @override
  Future<NotificationInbox> load({int offset = 0}) async =>
      delayed == null ? const NotificationInbox([], 3) : delayed!.future;
  @override
  Future<void> register(String token, String platform) async {
    if (fail) throw const ApiFailure('Chưa kết nối được máy chủ.');
    registrations.add(token);
  }

  @override
  Future<void> unregister(String token) async {
    removals.add(token);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    Get.testMode = true;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    Get.reset();
  });

  Future<void> cleanup(NotificationService service, PushStub push) async {
    service.onClose();
    await push.registered.close();
  }

  test(
    'Push asks permission on enable, registers FID and unregisters on logout',
    () async {
      final session = SessionService(initial: DemoAccounts.employee);
      final repo = NotificationStub();
      final push = PushStub();
      final service = NotificationService(
        session,
        repository: repo,
        messaging: push,
      );
      try {
        await service.start();
        expect(push.prompts, 0);
        expect(push.registrations, 0);
        expect(service.unread.value, 3);
        await service.enablePush();
        expect(push.prompts, 1);
        expect(repo.registrations, [push.fid]);
        expect(service.pushEnabled.value, isTrue);
        await service.disconnect();
        await session.signOut();
        expect(repo.removals, [push.fid]);
        expect(push.removals, 1);
        expect(service.pushEnabled.value, isFalse);
        expect(service.unread.value, 0);
      } finally {
        await cleanup(service, push);
      }
    },
  );

  test(
    'Granted permission restores registration without a new prompt; renewal removes old FID',
    () async {
      final session = SessionService(initial: DemoAccounts.employee);
      final repo = NotificationStub();
      final push = PushStub()..permission = AuthorizationStatus.authorized;
      final service = NotificationService(
        session,
        repository: repo,
        messaging: push,
      );
      try {
        await service.start();
        expect(push.prompts, 0);
        expect(repo.registrations, [push.fid]);
        push.registered.add('firebase-installation-02');
        await Future<void>.delayed(Duration.zero);
        expect(repo.registrations, [push.fid, 'firebase-installation-02']);
        expect(repo.removals, [push.fid]);
        await service.disconnect();
        push.registered.add('firebase-installation-03');
        await Future<void>.delayed(Duration.zero);
        expect(repo.registrations.length, 2);
      } finally {
        await cleanup(service, push);
      }
    },
  );

  test('A failed device registration remains retryable', () async {
    final session = SessionService(initial: DemoAccounts.employee);
    final repo = NotificationStub()..fail = true;
    final push = PushStub();
    final service = NotificationService(
      session,
      repository: repo,
      messaging: push,
    );
    try {
      await service.start();
      await expectLater(service.enablePush(), throwsA(isA<ApiFailure>()));
      expect(service.pushEnabled.value, isFalse);
      expect(service.enabling.value, isFalse);
      repo.fail = false;
      await service.enablePush();
      expect(service.pushEnabled.value, isTrue);
      expect(repo.registrations, [push.fid]);
    } finally {
      await cleanup(service, push);
    }
  });

  test(
    'Unread response from a logged-out account cannot update the badge',
    () async {
      final session = SessionService(initial: DemoAccounts.employee);
      final repo = NotificationStub()..delayed = Completer<NotificationInbox>();
      final push = PushStub();
      final service = NotificationService(
        session,
        repository: repo,
        messaging: push,
      );
      try {
        final pending = service.start();
        await Future<void>.delayed(Duration.zero);
        await session.signOut();
        repo.delayed!.complete(const NotificationInbox([], 99));
        await pending;
        expect(service.unread.value, 0);
        expect(repo.registrations, isEmpty);
      } finally {
        await cleanup(service, push);
      }
    },
  );
}
