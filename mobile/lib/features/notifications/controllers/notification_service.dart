import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../core/access/user_session.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../firebase_options.dart';
import '../repositories/notification_repository.dart';

@pragma('vm:entry-point')
Future<void> trainingPushBackground(RemoteMessage message) async {
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Notification payloads are displayed by Android/FCM without opening the app.
}

class NotificationService extends GetxService with WidgetsBindingObserver {
  NotificationService(
    this.session, {
    NotificationRepository? repository,
    FirebaseMessaging? messaging,
  }) : repository = repository ?? NotificationRepository(),
       _messaging = messaging;
  final SessionService session;
  final NotificationRepository repository;
  final FirebaseMessaging? _messaging;
  FirebaseMessaging get _fcm => _messaging ?? FirebaseMessaging.instance;
  final unread = 0.obs, pushEnabled = false.obs, enabling = false.obs;
  Timer? _timer;
  Worker? _sessionWorker;
  StreamSubscription<RemoteMessage>? _foreground, _opened;
  StreamSubscription<String>? _tokenRefresh;
  String? _token, _uid;
  bool _refreshing = false, _registering = false;
  String? _pendingRoute, _pendingUid, _pendingNotification;

  bool get supported =>
      kIsWeb || defaultTargetPlatform == TargetPlatform.android;

  Future<void> start() async {
    WidgetsBinding.instance.addObserver(this);
    _sessionWorker = ever(session.current, (_) => unawaited(_sessionChanged()));
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(refresh()),
    );
    if (supported) {
      _foreground = FirebaseMessaging.onMessage.listen((m) {
        if (m.data['uid'] == session.current.value?.userId) {
          unawaited(refresh());
        }
      });
      _opened = FirebaseMessaging.onMessageOpenedApp.listen(_handleMessage);
      _tokenRefresh = _fcm.onRegistered.listen((token) async {
        if (_registering || !session.isAuthenticated || !pushEnabled.value) {
          return;
        }
        try {
          final old = _token;
          await repository.register(token, kIsWeb ? 'web' : 'android');
          _token = token;
          if (old != null && old != token) await repository.unregister(old);
        } catch (_) {
          /* Retried on resume/sign-in. */
        }
      });
      try {
        final initial = await _fcm.getInitialMessage();
        if (initial != null) _handleMessage(initial);
      } catch (_) {
        /* Inbox works independently of device push support. */
      }
    }
    final course = Uri.base.queryParameters['training'];
    final request = Uri.base.queryParameters['request'];
    if (request != null && RegExp(r'^[a-f0-9-]{36}$').hasMatch(request)) {
      _pendingRoute = notificationDestination(
        'requestApproval',
        requestId: request,
      );
      _pendingNotification = Uri.base.queryParameters['notification'];
    } else if (course != null && RegExp(r'^[a-f0-9-]{36}$').hasMatch(course)) {
      _pendingRoute = notificationDestination('training', courseId: course);
      _pendingNotification = Uri.base.queryParameters['notification'];
    }
    await _sessionChanged();
  }

  Future<void> _sessionChanged() async {
    final currentUid = session.current.value?.userId;
    if (currentUid == _uid) return;
    _uid = currentUid;
    unread.value = 0;
    pushEnabled.value = false;
    if (currentUid == null) return;
    await refresh();
    if (supported) {
      try {
        final settings = await _fcm.getNotificationSettings();
        if (settings.authorizationStatus == AuthorizationStatus.authorized) {
          await _register(currentUid);
        }
      } catch (_) {
        /* Manual enable button provides an actionable error. */
      }
    }
    _openPending();
  }

  Future<void> refresh() async {
    if (!session.isAuthenticated || _refreshing) return;
    final uid = session.current.value!.userId;
    _refreshing = true;
    try {
      final inbox = await repository.load();
      if (session.current.value?.userId == uid) unread.value = inbox.unread;
    } catch (_) {
      /* Retain badge and retry on the next poll. */
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _register(String uid) async {
    if (session.current.value?.userId != uid || _registering) return;
    final key = kIsWeb ? await repository.webKey() : null;
    if (kIsWeb && (key == null || key.isEmpty)) {
      throw const ApiFailure(
        'Thông báo đẩy trên trình duyệt chưa được quản trị viên cấu hình. Bạn vẫn có thể xem thông báo trong ứng dụng.',
      );
    }
    _registering = true;
    final registered = Completer<String>();
    final subscription = _fcm.onRegistered.listen((fid) {
      if (!registered.isCompleted) registered.complete(fid);
    });
    try {
      await _fcm.register(vapidKey: key);
      final fid = await registered.future.timeout(const Duration(seconds: 30));
      if (session.current.value?.userId != uid) return;
      await repository.register(fid, kIsWeb ? 'web' : 'android');
      _token = fid;
      pushEnabled.value = true;
    } finally {
      await subscription.cancel();
      _registering = false;
    }
  }

  Future<void> enablePush() async {
    if (!supported || !session.isAuthenticated || enabling.value) return;
    enabling.value = true;
    final uid = session.current.value!.userId;
    try {
      final settings = await _fcm.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus != AuthorizationStatus.authorized &&
          settings.authorizationStatus != AuthorizationStatus.provisional) {
        throw const ApiFailure(
          'Quyền thông báo đang bị tắt. Hãy cho phép thông báo trong cài đặt trình duyệt hoặc điện thoại.',
        );
      }
      await _fcm.setAutoInitEnabled(true);
      await _register(uid);
    } on ApiFailure {
      rethrow;
    } catch (_) {
      throw const ApiFailure(
        'Chưa bật được thông báo đẩy. Kiểm tra kết nối mạng và quyền thông báo, rồi thử lại.',
      );
    } finally {
      enabling.value = false;
    }
  }

  Future<void> disconnect() async {
    // Delete the installation token even when API logout cleanup fails.
    final token = _token;
    pushEnabled.value = false;
    try {
      if (token != null) await repository.unregister(token);
    } catch (_) {}
    try {
      if (supported) await _fcm.unregister();
    } catch (_) {}
    _token = null;
    _pendingRoute = null;
    _pendingUid = null;
    _pendingNotification = null;
  }

  void _handleMessage(RemoteMessage message) {
    final route = notificationDestination(
      message.data['kind'] as String? ?? '',
      courseId: message.data['course_id'] as String? ?? '',
      requestId: message.data['request_id'] as String? ?? '',
    );
    if (route == null) return;
    _pendingRoute = route;
    _pendingUid = message.data['uid'];
    _pendingNotification = message.data['notification_id'];
    _openPending();
  }

  void _openPending() {
    if (_pendingRoute == null || !session.isAuthenticated) return;
    if (_pendingUid != null && _pendingUid != session.current.value?.userId) {
      _pendingRoute = null;
      _pendingUid = null;
      _pendingNotification = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (Get.key.currentState == null ||
          _pendingRoute == null ||
          !session.isAuthenticated) {
        return;
      }
      final route = _pendingRoute!;
      final notification = _pendingNotification;
      _pendingRoute = null;
      _pendingUid = null;
      _pendingNotification = null;
      Get.toNamed(route);
      unawaited(() async {
        try {
          if (notification != null) await repository.markRead(notification);
        } catch (_) {}
        await refresh();
      }());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(refresh());
    if (supported && session.isAuthenticated) {
      unawaited(() async {
        try {
          final settings = await _fcm.getNotificationSettings();
          if (settings.authorizationStatus == AuthorizationStatus.authorized) {
            await _register(session.current.value!.userId);
          } else {
            pushEnabled.value = false;
          }
        } catch (_) {}
      }());
    }
  }

  @override
  void onClose() {
    _timer?.cancel();
    _sessionWorker?.dispose();
    _foreground?.cancel();
    _opened?.cancel();
    _tokenRefresh?.cancel();
    repository.close();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }
}
