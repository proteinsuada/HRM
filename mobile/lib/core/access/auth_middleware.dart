import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../app/app_routes.dart';
import 'user_session.dart';

class AuthMiddleware extends GetMiddleware {
  AuthMiddleware() : super(priority: -100);
  @override
  RouteSettings? redirect(String? route) =>
      Get.isRegistered<SessionService>() &&
          Get.find<SessionService>().isAuthenticated
      ? null
      : const RouteSettings(name: AppRoutes.login);
}

class GuestMiddleware extends GetMiddleware {
  @override
  RouteSettings? redirect(String? route) =>
      Get.isRegistered<SessionService>() &&
          Get.find<SessionService>().isAuthenticated
      ? const RouteSettings(name: AppRoutes.home)
      : null;
}
