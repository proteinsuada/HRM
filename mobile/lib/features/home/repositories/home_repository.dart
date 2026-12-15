import '../models/home_data.dart';

abstract class HomeRepository {
  Future<HomeData?> fetchHome({DemoScenario scenario = DemoScenario.populated});
  Future<HomeData> recordAttendance();
}
