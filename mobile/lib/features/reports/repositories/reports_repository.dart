import 'dart:typed_data';
import 'dart:math';
import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;
import 'package:image_picker/image_picker.dart';
import '../../../core/network/hrm_api_client.dart';

typedef ReportJson = Map<String, dynamic>;
List<ReportJson> reportRows(dynamic value) => (value as List? ?? [])
    .map((e) => Map<String, dynamic>.from(e as Map))
    .toList();
String reportKey() => List.generate(
  24,
  (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
).join();

abstract class ReportsRepository {
  Future<ReportJson> list({
    String query = '',
    String? from,
    String? to,
    int offset = 0,
  });
  Future<ReportJson> recipients();
  Future<String> create(ReportJson body);
  Future<ReportJson> detail(
    String id, {
    String query = '',
    String store = '',
    String status = 'all',
    int offset = 0,
  });
  Future<ReportJson> person(String id, String uid, {int offset = 0});
  Future<ReportJson> edit(String id, String submissionId);
  Future<ReportJson> save(String id, String content, int revision);
  Future<ReportJson> upload(String id, String key, Uint8List bytes);
  Future<ReportJson> remove(String id, String imageId);
  Future<void> submit(String id, ReportJson body);
  Future<void> review(String id, String uid, ReportJson body);
  Future<Uint8List> image(String id);
}

class ApiReportsRepository implements ReportsRepository {
  ApiReportsRepository({HrmApiClient? api}) : _api = api ?? HrmApiClient();
  final HrmApiClient _api;
  void close() => _api.close();
  String path(String id) => '/api/reports/${Uri.encodeComponent(id)}';
  String queryPath(String base, Map<String, String> query) =>
      Uri(path: base, queryParameters: query).toString();
  @override
  Future<ReportJson> list({
    String query = '',
    String? from,
    String? to,
    int offset = 0,
  }) => _api.request(
    'GET',
    queryPath('/api/reports', {
      'q': query,
      'offset': '$offset',
      'from_date': ?from,
      'to_date': ?to,
    }),
  );
  @override
  Future<ReportJson> recipients() =>
      _api.request('GET', '/api/reports/recipients');
  @override
  Future<String> create(ReportJson body) async =>
      (await _api.request('POST', '/api/reports', body: body))['id'] as String;
  @override
  Future<ReportJson> detail(
    String id, {
    String query = '',
    String store = '',
    String status = 'all',
    int offset = 0,
  }) => _api.request(
    'GET',
    queryPath(path(id), {
      'q': query,
      'store_id': store,
      'status': status,
      'offset': '$offset',
    }),
  );
  @override
  Future<ReportJson> person(String id, String uid, {int offset = 0}) =>
      _api.request(
        'GET',
        '${path(id)}/people/${Uri.encodeComponent(uid)}?offset=$offset',
      );
  @override
  Future<ReportJson> edit(String id, String submissionId) => _api.request(
    'POST',
    '${path(id)}/edit',
    body: {'submission_id': submissionId},
  );
  @override
  Future<ReportJson> save(String id, String content, int revision) =>
      _api.request(
        'PATCH',
        '${path(id)}/draft',
        body: {'content': content, 'expected_revision': revision},
      );
  @override
  Future<ReportJson> upload(String id, String key, Uint8List bytes) =>
      _api.request('POST', '${path(id)}/draft/images/$key', bytes: bytes);
  @override
  Future<ReportJson> remove(String id, String imageId) => _api.request(
    'DELETE',
    '${path(id)}/draft/images/${Uri.encodeComponent(imageId)}',
  );
  @override
  Future<void> submit(String id, ReportJson body) async {
    await _api.request('POST', '${path(id)}/submit', body: body);
  }

  @override
  Future<void> review(String id, String uid, ReportJson body) async {
    await _api.request(
      'POST',
      '${path(id)}/people/${Uri.encodeComponent(uid)}/reviews',
      body: body,
    );
  }

  @override
  Future<Uint8List> image(String id) =>
      _api.download('/api/reports/images/${Uri.encodeComponent(id)}');
}

class ReportLocalImage {
  ReportLocalImage(this.bytes, {String? key}) : key = key ?? reportKey();
  final Uint8List bytes;
  final String key;
}

class ReportPhotoPicker {
  ReportPhotoPicker({ImagePicker? picker}) : _picker = picker ?? ImagePicker();
  final ImagePicker _picker;
  Future<List<ReportLocalImage>> pick({
    required bool camera,
    required int remaining,
  }) async {
    try {
      return await _pickImages(camera: camera, remaining: remaining);
    } on ApiFailure {
      rethrow;
    } on MissingPluginException {
      throw const ApiFailure(
        'Chức năng chọn ảnh chưa được nạp. Vui lòng chạy lại ứng dụng.',
      );
    } on UnimplementedError {
      throw const ApiFailure(
        'Chức năng chọn ảnh chưa được nạp. Vui lòng chạy lại ứng dụng.',
      );
    } on UnsupportedError {
      throw const ApiFailure(
        'Thiết bị hiện tại chưa hỗ trợ chụp ảnh tại đây. Hãy chọn ảnh từ thư viện.',
      );
    } on PlatformException catch (e) {
      throw ApiFailure(switch (e.code) {
        'camera_access_denied' || 'camera_access_restricted' =>
          'Chưa có quyền dùng máy ảnh. Hãy cấp quyền máy ảnh hoặc chọn ảnh từ thư viện.',
        'photo_access_denied' || 'photo_access_restricted' =>
          'Chưa có quyền truy cập ảnh. Hãy cấp quyền truy cập ảnh cho ứng dụng rồi thử lại.',
        'already_active' || 'multiple_request' =>
          'Bộ chọn ảnh đang mở. Hãy hoàn tất hoặc đóng cửa sổ chọn ảnh trước.',
        'no_available_camera' || 'camera_unavailable' =>
          'Chưa tìm thấy máy ảnh khả dụng. Hãy chọn ảnh từ thư viện.',
        _ => 'Chưa thể chọn ảnh. Vui lòng thử chọn lại từ thư viện.',
      });
    } catch (_) {
      throw const ApiFailure(
        'Chưa thể đọc ảnh. Vui lòng chọn lại ảnh JPG, PNG hoặc WebP từ thư viện.',
      );
    }
  }

  Future<List<ReportLocalImage>> _pickImages({
    required bool camera,
    required int remaining,
  }) async {
    if (remaining < 1) return [];
    final List<XFile> files;
    if (camera || remaining == 1) {
      final file = await _picker.pickImage(
        source: camera ? ImageSource.camera : ImageSource.gallery,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 80,
      );
      files = file == null ? [] : [file];
    } else {
      files = await _picker.pickMultiImage(
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 80,
        limit: remaining,
      );
    }
    final result = <ReportLocalImage>[];
    for (final file in files.take(remaining)) {
      if (await file.length() > 5 * 1024 * 1024) {
        throw const ApiFailure('Mỗi ảnh tối đa 5 MB. Hãy chọn ảnh nhỏ hơn.');
      }
      result.add(ReportLocalImage(await file.readAsBytes()));
    }
    return result;
  }
}
