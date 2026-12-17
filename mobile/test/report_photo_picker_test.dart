import 'dart:typed_data';
import 'package:flutter/services.dart' show MissingPluginException, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:hrm_mobile/core/network/hrm_api_client.dart';
import 'package:hrm_mobile/features/reports/repositories/reports_repository.dart';

class DevicePickerStub extends Fake implements ImagePicker {
  Object? failure;
  List<XFile> files = [];
  ImageSource? source;
  int? limit;
  int calls = 0;
  @override
  Future<XFile?> pickImage({
    required ImageSource source,
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    bool requestFullMetadata = true,
  }) async {
    calls++;
    this.source = source;
    if (failure != null) throw failure!;
    return files.isEmpty ? null : files.first;
  }

  @override
  Future<List<XFile>> pickMultiImage({
    double? maxWidth,
    double? maxHeight,
    int? imageQuality,
    int? limit,
    bool requestFullMetadata = true,
  }) async {
    calls++;
    this.limit = limit;
    if (failure != null) throw failure!;
    return files;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Missing picker registration gives a specific restart instruction',
    () async {
      for (final error in [
        MissingPluginException(),
        UnimplementedError('getMultiImageWithOptions'),
      ]) {
        final device = DevicePickerStub()..failure = error;
        await expectLater(
          ReportPhotoPicker(picker: device).pick(camera: false, remaining: 5),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.message,
              'message',
              contains('chưa được nạp'),
            ),
          ),
        );
      }
    },
  );
  test(
    'Camera, photo permission and busy picker failures offer an actionable message',
    () async {
      for (final entry in {
        'camera_access_denied': 'quyền dùng máy ảnh',
        'photo_access_denied': 'quyền truy cập ảnh',
        'already_active': 'đang mở',
        'no_available_camera': 'máy ảnh khả dụng',
      }.entries) {
        final device = DevicePickerStub()
          ..failure = PlatformException(code: entry.key);
        await expectLater(
          ReportPhotoPicker(picker: device).pick(camera: true, remaining: 5),
          throwsA(
            isA<ApiFailure>().having(
              (e) => e.message,
              'message',
              contains(entry.value),
            ),
          ),
        );
      }
      final device = DevicePickerStub()
        ..failure = UnsupportedError('No desktop camera');
      await expectLater(
        ReportPhotoPicker(picker: device).pick(camera: true, remaining: 1),
        throwsA(
          isA<ApiFailure>().having(
            (e) => e.message,
            'message',
            contains('chọn ảnh từ thư viện'),
          ),
        ),
      );
    },
  );
  test('Canceling a picker leaves the draft unchanged', () async {
    final device = DevicePickerStub();
    final picker = ReportPhotoPicker(picker: device);
    expect(await picker.pick(camera: false, remaining: 5), isEmpty);
    expect(await picker.pick(camera: true, remaining: 5), isEmpty);
  });
  test(
    'Gallery uses the remaining quota and camera uses the single capture flow',
    () async {
      final device = DevicePickerStub()
        ..files = [
          XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'photo.jpg'),
          XFile.fromData(Uint8List.fromList([4, 5, 6]), name: 'photo2.jpg'),
        ];
      final picker = ReportPhotoPicker(picker: device);
      expect(await picker.pick(camera: false, remaining: 2), hasLength(2));
      expect(device.limit, 2);
      expect(await picker.pick(camera: false, remaining: 1), hasLength(1));
      expect(device.source, ImageSource.gallery);
      expect(await picker.pick(camera: true, remaining: 2), hasLength(1));
      expect(device.source, ImageSource.camera);
      final count = device.calls;
      expect(await picker.pick(camera: false, remaining: 0), isEmpty);
      expect(device.calls, count);
    },
  );
  test('An oversized image is rejected before upload', () async {
    final device = DevicePickerStub()
      ..files = [
        XFile.fromData(Uint8List(5 * 1024 * 1024 + 1), name: 'too-large.jpg'),
      ];
    await expectLater(
      ReportPhotoPicker(picker: device).pick(camera: false, remaining: 1),
      throwsA(
        isA<ApiFailure>().having((e) => e.message, 'message', contains('5 MB')),
      ),
    );
  });
}
