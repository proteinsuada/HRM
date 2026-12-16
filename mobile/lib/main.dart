import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import 'app/app.dart';
import 'firebase_options.dart';
import 'core/access/user_session.dart';
import 'features/auth/controllers/firebase_session_service.dart';
import 'features/auth/repositories/auth_repository.dart';
import 'features/auth/repositories/firebase_auth_repository.dart';
import 'features/notifications/controllers/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseMessaging.onBackgroundMessage(trainingPushBackground);

  final repository = FirebaseAuthRepository();
  await repository.auth.setLanguageCode('vi');
  final session = Get.put(
    SessionService(
      onSignOut: () async {
        if (Get.isRegistered<NotificationService>()) {
          await Get.find<NotificationService>().disconnect();
        }
        await repository.auth.signOut();
      },
      allowUserSwitch: false,
    ),
    permanent: true,
  );
  Get.put<AuthRepository>(repository, permanent: true);
  final coordinator = Get.put(
    FirebaseSessionService(repository, session),
    permanent: true,
  );
  await coordinator.restore();

  runApp(const HrmApp());
  final notifications = Get.put(NotificationService(session), permanent: true);
  unawaited(notifications.start());
}
