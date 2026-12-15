import 'package:get/get.dart';
import '../../features/requests/models/employee_request.dart';
import '../../features/requests/repositories/request_catalog.dart';
import '../access/user_session.dart';

/// Shared in-memory data survives account switches, but not app restarts.
class DemoStore extends GetxService {
  DemoStore({DateTime Function()? clock}) : clock = clock ?? DateTime.now {
    final now = this.clock();
    for (final entry in [
      DemoAccounts.employee,
      DemoAccounts.northernEmployee,
      DemoAccounts.manager,
    ]) {
      final kind = entry.role == UserRole.employee
          ? RequestKind.attendanceCorrection
          : RequestKind.leave;
      final type = RequestCatalog.type(kind);
      final id = 'DEMO-${++sequence}';
      requests[id] = EmployeeRequest(
        id: id,
        ownerId: entry.userId,
        ownerName: entry.name,
        regionId: entry.regionId,
        regionName: entry.regionName,
        type: type,
        draft: RequestDraft(
          kind: kind,
          date: DateTime(now.year, now.month, now.day),
          reason: kind == RequestKind.leave
              ? 'Xin nghỉ để giải quyết việc cá nhân.'
              : 'Quên chấm công vào ca, đề nghị bổ sung giờ thực tế.',
          correction: kind == RequestKind.attendanceCorrection
              ? CorrectionKind.checkIn
              : null,
          inMinutes: kind == RequestKind.attendanceCorrection ? 480 : null,
        ),
        createdAt: now,
      );
    }
  }
  final DateTime Function() clock;
  final Map<String, EmployeeRequest> requests = {};
  final changes = 0.obs;
  int sequence = 0;
  bool payrollClosed = false;
  void notifyChanged() => changes.value++;
}
