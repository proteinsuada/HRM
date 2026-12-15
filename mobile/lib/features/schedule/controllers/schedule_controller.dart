import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../../requests/models/employee_request.dart';
import '../models/month_schedule.dart';
import '../repositories/schedule_repository.dart';

enum ScheduleStatus { loading, ready, empty, error, forbidden }

class ScheduleController extends GetxController {
  ScheduleController(this.repository, this.access, this.store) {
    selectedDay.value = repository.today;
    month.value = DateTime(selectedDay.value.year, selectedDay.value.month);
  }
  final ScheduleRepository repository;
  final AccessService access;
  final DemoStore store;
  final month = DateTime(2000).obs;
  final selectedDay = DateTime(2000).obs;
  final schedule = Rxn<MonthSchedule>();
  final status = ScheduleStatus.loading.obs;
  final List<Worker> _workers = [];
  int _generation = 0;
  String get monthLabel => 'Tháng ${month.value.month}, ${month.value.year}';
  DateTime get today => repository.today;
  List<CalendarShift> get selectedShifts =>
      schedule.value?.onDay(selectedDay.value) ?? const [];
  bool get canRegister => access.can(AppPermission.registerShifts);

  @override
  void onInit() {
    super.onInit();
    _workers.add(ever<UserSession?>(access.session.current, (_) => load()));
    _workers.add(ever<int>(store.changes, (_) => load()));
    load();
  }

  Future<void> load() async {
    final generation = ++_generation;
    final requestedMonth = month.value;
    schedule.value = null;
    status.value = ScheduleStatus.loading;
    try {
      final result = await repository.fetchMonth(requestedMonth);
      if (isClosed || generation != _generation) return;
      schedule.value = result;
      status.value = result.shifts.isEmpty
          ? ScheduleStatus.empty
          : ScheduleStatus.ready;
    } on AccessDenied {
      if (!isClosed && generation == _generation) {
        status.value = ScheduleStatus.forbidden;
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        status.value = ScheduleStatus.error;
      }
    }
  }

  void moveMonth(int offset) {
    month.value = DateTime(month.value.year, month.value.month + offset);
    selectedDay.value = month.value;
    load();
  }

  void selectDay(DateTime day) {
    if (day.year == month.value.year && day.month == month.value.month) {
      selectedDay.value = requestDay(day);
    }
  }

  void goToToday() {
    final day = repository.today;
    selectedDay.value = day;
    final target = DateTime(day.year, day.month);
    if (month.value != target) {
      month.value = target;
      load();
    }
  }

  @override
  void onClose() {
    for (final worker in _workers) {
      worker.dispose();
    }
    super.onClose();
  }
}
