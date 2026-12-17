import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../../../app/app_routes.dart';
import '../../../core/access/user_session.dart';
import '../models/demo_login_account.dart';
import '../repositories/firebase_auth_repository.dart';

class FirebaseSessionService extends GetxService with WidgetsBindingObserver {
  FirebaseSessionService(this.repository, this.session);
  final FirebaseAuthRepository repository;
  final SessionService session;
  StreamSubscription<dynamic>? _subscription;
  bool _checking = false;

  Future<void> restore() async {
    final user = await repository.auth.authStateChanges().first;
    if (user != null) {
      try {
        await user.reload();
        final current = repository.auth.currentUser;
        if (current != null) {
          session.signIn(await repository.readSession(current, refresh: true));
        }
      } on AuthFailure {
        await session.signOut();
      } catch (_) {
        // Fail closed: offline restoration does not grant access to the app.
        await session.signOut();
      }
    }
    _subscription = repository.auth.idTokenChanges().listen(
      (user) async {
        if (user == null) {
          if (session.isAuthenticated) await _expire();
        } else if (session.isAuthenticated) {
          await _refresh(reload: false);
        }
      },
      onError: (_) async {
        await _expire();
      },
    );
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> _expire() async {
    await session.signOut();
    if (Get.key.currentState != null) Get.offAllNamed(AppRoutes.login);
  }

  Future<void> _refresh({required bool reload}) async {
    if (_checking) return;
    final revision = session.revision;
    _checking = true;
    try {
      var user = repository.auth.currentUser;
      if (reload && user != null) {
        await user.reload();
        user = repository.auth.currentUser;
      }
      if (user == null) {
        await _expire();
        return;
      }
      final profile = await repository.readSession(user, refresh: reload);
      if (session.revision != revision || !session.isAuthenticated) return;
      final old = session.current.value!;
      if (old.role != profile.role ||
          old.employeeCode != profile.employeeCode ||
          old.isAdmin != profile.isAdmin ||
          old.regionId != profile.regionId ||
          old.storeId != profile.storeId ||
          old.storeName != profile.storeName ||
          old.regionName != profile.regionName ||
          old.location != profile.location ||
          old.name != profile.name ||
          old.managedRegionIds.join(',') !=
              profile.managedRegionIds.join(',')) {
        session.signIn(profile);
        if (Get.key.currentState != null) Get.offAllNamed(AppRoutes.home);
      }
    } on AuthFailure {
      await _expire();
    } catch (_) {
      // A failed refresh must not keep previously cached permissions usable.
      await _expire();
    } finally {
      _checking = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && session.isAuthenticated) {
      unawaited(_refresh(reload: true));
    }
  }

  @override
  void onClose() {
    _subscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.onClose();
  }
}
