import 'package:geolocator/geolocator.dart';
import '../../../core/network/hrm_api_client.dart';

abstract class AttendanceGps {
  Future<Map<String, dynamic>> current();
}

class DeviceAttendanceGps implements AttendanceGps {
  @override
  Future<Map<String, dynamic>> current() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const ApiFailure('Hãy bật vị trí GPS trên điện thoại rồi thử lại.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      throw const ApiFailure(
        'Quyền vị trí đã bị từ chối. Hãy mở Cài đặt ứng dụng và cho phép vị trí chính xác.',
      );
    }
    if (permission == LocationPermission.denied) {
      throw const ApiFailure(
        'Cần quyền vị trí chính xác để chấm công tại điểm bán.',
      );
    }
    final position = await Geolocator.getCurrentPosition(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 30),
      ),
    );
    if (position.isMocked) {
      throw const ApiFailure(
        'Phát hiện GPS giả lập. Hãy tắt giả lập vị trí rồi thử lại.',
      );
    }
    return {
      'latitude': position.latitude,
      'longitude': position.longitude,
      'accuracy': position.accuracy,
      'captured_at': position.timestamp.toUtc().toIso8601String(),
      'is_mocked': position.isMocked,
    };
  }
}
