import 'package:get/get.dart';
import 'user_session.dart';

enum AppPermission {
  viewProfile,
  manageRegions,
  manageStores,
  manageEmployees,
  assignShifts,
  registerShifts,
  recordAttendance,
  createRequests,
  approveRequests,
  viewTimesheets,
  viewPayroll,
  closePayroll,
  viewReports,
  viewSchedule,
  viewKpi,
  viewTraining,
}

enum AccessScope { self, region, all }

class AccessDenied implements Exception {
  const AccessDenied([
    this.message = 'Bạn không có quyền thực hiện thao tác này.',
  ]);
  final String message;
  @override
  String toString() => message;
}

class AccessService extends GetxService {
  AccessService(this.session, {this.allowSelfApproval = false});
  final SessionService session;
  // Independent from the scope of approval; defaults to no self approval.
  final bool allowSelfApproval;

  Map<AppPermission, AccessScope> get grants {
    final user = session.current.value;
    if (user == null) return const {};
    final role = user.role;
    return {
      AppPermission.viewProfile: AccessScope.self,
      AppPermission.recordAttendance: AccessScope.self,
      AppPermission.createRequests: AccessScope.self,
      AppPermission.viewSchedule: AccessScope.self,
      AppPermission.viewPayroll:
          !session.allowUserSwitch && role != UserRole.employee
          ? role == UserRole.director
                ? AccessScope.all
                : AccessScope.region
          : AccessScope.self,
      AppPermission.viewTraining: AccessScope.self,
      AppPermission.viewKpi: role == UserRole.director
          ? AccessScope.all
          : role == UserRole.regionalManager
          ? AccessScope.region
          : AccessScope.self,
      AppPermission.viewTimesheets: role == UserRole.director
          ? AccessScope.all
          : role == UserRole.regionalManager
          ? AccessScope.region
          : AccessScope.self,
      AppPermission.viewReports: role == UserRole.director
          ? AccessScope.all
          : role == UserRole.regionalManager
          ? AccessScope.region
          : AccessScope.self,
      if (role == UserRole.employee)
        AppPermission.registerShifts: AccessScope.self,
      if (role == UserRole.employee && !session.allowUserSwitch)
        AppPermission.manageStores: AccessScope.self,
      if (role == UserRole.regionalManager && !session.allowUserSwitch)
        AppPermission.manageRegions: AccessScope.region,
      if (role != UserRole.employee) ...{
        AppPermission.manageStores: role == UserRole.director
            ? AccessScope.all
            : AccessScope.region,
        if (user.isAdmin ||
            session.allowUserSwitch ||
            role == UserRole.regionalManager)
          AppPermission.manageEmployees: role == UserRole.director
              ? AccessScope.all
              : AccessScope.region,
        AppPermission.assignShifts: role == UserRole.director
            ? AccessScope.all
            : AccessScope.region,
        AppPermission.approveRequests: role == UserRole.director
            ? AccessScope.all
            : AccessScope.region,
      },
      if (role == UserRole.director) ...{
        AppPermission.manageRegions: AccessScope.all,
        AppPermission.closePayroll: AccessScope.all,
      },
      if (role == UserRole.regionalManager && !session.allowUserSwitch)
        AppPermission.closePayroll: AccessScope.region,
    };
  }

  bool can(AppPermission permission) => grants.containsKey(permission);

  bool allows(
    AppPermission permission, {
    required String ownerId,
    required String regionId,
  }) => switch (grants[permission]) {
    AccessScope.all => true,
    AccessScope.region => session.current.value!.managedRegionIds.contains(
      regionId,
    ),
    AccessScope.self => session.current.value!.userId == ownerId,
    null => false,
  };

  bool canApprove({required String ownerId, required String regionId}) =>
      (allowSelfApproval || ownerId != session.current.value?.userId) &&
      allows(
        AppPermission.approveRequests,
        ownerId: ownerId,
        regionId: regionId,
      );

  void require(AppPermission permission) {
    if (!can(permission)) throw const AccessDenied();
  }

  void requireSameSession(int revision) {
    if (!session.isAuthenticated || session.revision != revision) {
      throw const AccessDenied(
        'Tài khoản demo đã thay đổi. Vui lòng thực hiện lại.',
      );
    }
  }

  String scopeLabel(AppPermission permission) => switch (grants[permission]) {
    AccessScope.all => 'Toàn hệ thống',
    AccessScope.region => 'Khu vực phụ trách',
    AccessScope.self => 'Cá nhân',
    null => 'Không có quyền',
  };
}
