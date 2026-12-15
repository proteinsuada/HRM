import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../models/workspace_module.dart';

abstract class WorkspaceRepository {
  Future<List<WorkspaceRecord>> fetch(WorkspaceModule module);
  Future<void> closePayroll();
}

class MockWorkspaceRepository implements WorkspaceRepository {
  MockWorkspaceRepository(
    this.session,
    this.access,
    this.store, {
    this.delay = const Duration(milliseconds: 400),
  });
  final SessionService session;
  final AccessService access;
  final DemoStore store;
  final Duration delay;

  @override
  Future<List<WorkspaceRecord>> fetch(WorkspaceModule module) async {
    final revision = session.revision;
    access.require(module.permission);
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    final records = switch (module) {
      WorkspaceModule.regions => [
        const WorkspaceRecord(
          id: 'south',
          ownerId: '',
          regionId: 'south',
          title: 'Miền Nam',
          subtitle: 'Khu vực demo',
          details: ['Quản lý: Bình', 'Điểm bán: Điện máy Demo • Quận 7'],
        ),
        const WorkspaceRecord(
          id: 'north',
          ownerId: '',
          regionId: 'north',
          title: 'Miền Bắc',
          subtitle: 'Khu vực demo',
          details: ['Điểm bán: Điện máy Demo • Cầu Giấy'],
        ),
      ],
      WorkspaceModule.closePayroll => [
        WorkspaceRecord(
          id: 'current-period',
          ownerId: '',
          regionId: '',
          title: 'Kỳ lương demo hiện tại',
          subtitle: store.payrollClosed ? 'Đã chốt' : 'Chưa chốt',
          details: [
            'Thao tác chỉ cập nhật dữ liệu minh họa trong phiên chạy.',
            'Chưa có tính lương hoặc thanh toán thực tế.',
          ],
        ),
      ],
      _ => [
        for (final user in DemoAccounts.all)
          WorkspaceRecord(
            id: user.userId,
            ownerId: user.userId,
            regionId: user.regionId,
            title: module == WorkspaceModule.stores ? user.location : user.name,
            subtitle: '${user.role.label} • ${user.regionName}',
            details: switch (module) {
              WorkspaceModule.stores => [
                user.location,
                'Khu vực: ${user.regionName}',
              ],
              WorkspaceModule.employees => [
                'Vai trò: ${user.role.label}',
                'Địa điểm: ${user.location}',
              ],
              WorkspaceModule.shifts => [
                user.schedule.label,
                user.schedule.hours,
                user.schedule.days,
              ],
              WorkspaceModule.timesheets => [
                'Lịch: ${user.schedule.hours}',
                'Ngày công minh họa: 12',
                'Chưa đối soát công thực tế.',
              ],
              WorkspaceModule.payroll => [
                'Thu nhập minh họa: 9.000.000 đ',
                store.payrollClosed
                    ? 'Kỳ lương demo đã chốt'
                    : 'Kỳ lương demo chưa chốt',
              ],
              WorkspaceModule.reports => [
                'Doanh số minh họa: 68.500.000 đ',
                'Báo cáo theo phạm vi được cấp quyền.',
              ],
              _ => [],
            },
          ),
      ],
    };
    return records
        .where(
          (record) => access.allows(
            module.permission,
            ownerId: record.ownerId,
            regionId: record.regionId,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> closePayroll() async {
    final revision = session.revision;
    access.require(AppPermission.closePayroll);
    await Future<void>.delayed(delay);
    access.requireSameSession(revision);
    access.require(AppPermission.closePayroll);
    if (store.payrollClosed) {
      throw const FormatException('Kỳ lương demo đã được chốt.');
    }
    store.payrollClosed = true;
    store.notifyChanged();
  }
}
