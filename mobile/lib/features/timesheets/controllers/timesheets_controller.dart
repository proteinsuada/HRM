import 'package:get/get.dart';
import '../../../core/access/access_service.dart';
import '../../../core/access/user_session.dart';
import '../../../core/demo/demo_store.dart';
import '../models/month_timesheet.dart';
import '../repositories/timesheets_repository.dart';

enum TimesheetsStatus { loading, ready, empty, error, forbidden }

class TimesheetsController extends GetxController {
  TimesheetsController(this.repository, this.access, this.store) {
    month.value = DateTime(repository.today.year, repository.today.month);
  }
  final TimesheetsRepository repository;
  final AccessService access;
  final DemoStore store;
  final month = DateTime(2000).obs;
  final employeeId = RxnString();
  final report = Rxn<MonthTimesheet>();
  final status = TimesheetsStatus.loading.obs;
  final List<Worker> _workers = [];
  int _generation = 0;
  String get monthLabel => 'Tháng ${month.value.month}, ${month.value.year}';

  @override
  void onInit() {
    super.onInit();
    _workers.add(
      ever<UserSession?>(access.session.current, (_) {
        employeeId.value = null;
        load();
      }),
    );
    _workers.add(ever<int>(store.changes, (_) => load()));
    load();
  }

  Future<void> load() async {
    final generation = ++_generation;
    report.value = null;
    status.value = TimesheetsStatus.loading;
    try {
      final result = await repository.fetchMonth(
        month.value,
        employeeId: employeeId.value,
      );
      if (isClosed || generation != _generation) return;
      report.value = result;
      status.value = result.days.isEmpty
          ? TimesheetsStatus.empty
          : TimesheetsStatus.ready;
    } on AccessDenied {
      if (!isClosed && generation == _generation) {
        status.value = TimesheetsStatus.forbidden;
      }
    } catch (_) {
      if (!isClosed && generation == _generation) {
        status.value = TimesheetsStatus.error;
      }
    }
  }

  void moveMonth(int offset) {
    month.value = DateTime(month.value.year, month.value.month + offset);
    load();
  }

  void currentMonth() {
    final date = repository.today;
    month.value = DateTime(date.year, date.month);
    load();
  }

  void selectEmployee(String? value) {
    employeeId.value = value;
    load();
  }

  @override
  void onClose() {
    for (final worker in _workers) {
      worker.dispose();
    }
    super.onClose();
  }
}
