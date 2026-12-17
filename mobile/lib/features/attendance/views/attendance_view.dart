import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/network/hrm_api_client.dart';
import '../../../core/widgets/app_card.dart';
import '../repositories/attendance_repository.dart';
import '../services/gps_service.dart';
import 'face_capture_view.dart';

class AttendanceView extends StatefulWidget {
  const AttendanceView({
    super.key,
    this.repository,
    this.gps,
    this.capture,
    this.androidSupported,
  });
  final AttendanceRepository? repository;
  final AttendanceGps? gps;
  final FaceCapture? capture;
  final bool? androidSupported;
  @override
  State<AttendanceView> createState() => _AttendanceViewState();
}

class _AttendanceViewState extends State<AttendanceView> {
  late final _repository = widget.repository ?? ApiAttendanceRepository();
  late final _gps = widget.gps ?? DeviceAttendanceGps();
  Map<String, dynamic>? _data, _pending;
  bool _loading = true, _busy = false;
  String? _error, _stage;
  bool get _supported =>
      widget.androidSupported ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    if (widget.repository == null && _repository is ApiAttendanceRepository) {
      _repository.close();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await _repository.load();
      if (mounted) setState(() => _data = data);
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Chưa tải được trạng thái chấm công.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _consent() async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Đăng ký khuôn mặt chấm công'),
          content: Text(
            'Ứng dụng dùng ảnh camera để đối chiếu danh tính khi vào/ra ca. Hồ sơ được mã hóa; chỉ bạn và người có quyền xác minh được xem ảnh. ${_data?['is_manager'] == true ? 'Giám đốc' : 'Quản lý hoặc giám đốc'} phải đối chiếu trực tiếp trước khi duyệt. Bạn có thể liên hệ giám đốc để được hỗ trợ hoặc đăng ký lại.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Để sau'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Đồng ý đăng ký'),
            ),
          ],
        ),
      ) ??
      false;
  Future<void> _perform(String purpose) async {
    if (_busy || !_supported) return;
    if (purpose == 'enroll' && !await _consent()) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _pending = null;
      _stage = 'Đang tạo phiên xác thực…';
    });
    try {
      final challenge = await _repository.challenge(purpose);
      if (!mounted) return;
      final images = await (widget.capture ?? captureFace)(
        context,
        (challenge['poses'] as List).cast<String>(),
      );
      if (images == null || !mounted) return;
      Map<String, dynamic>? gps;
      String? locationKey;
      if (purpose != 'enroll') {
        setState(() => _stage = 'Đang lấy GPS chính xác…');
        gps = await _gps.current();
        if (_data?['is_manager'] == true) {
          final locations = await _repository.resolveLocation(
            challenge['id'] as String,
            gps,
          );
          if (!mounted) return;
          if (locations.isEmpty) {
            throw const ApiFailure(
              'Chưa xác định được địa điểm được phép chấm công.',
            );
          }
          if (locations.length == 1) {
            locationKey = locations.single['key'] as String;
          } else {
            setState(() => _stage = null);
            locationKey = await showDialog<String>(
              context: context,
              builder: (context) => SimpleDialog(
                title: const Text('Bạn đang chấm công tại đâu?'),
                children: [
                  for (final place in locations)
                    SimpleDialogOption(
                      onPressed: () =>
                          Navigator.pop(context, place['key'] as String),
                      child: Text(
                        '${place['kind'] == 'office' ? 'Văn phòng' : 'Điểm bán'} • ${place['name']}\nCách ${(place['distance_meters'] as num).round()} m',
                      ),
                    ),
                ],
              ),
            );
            if (locationKey == null || !mounted) return;
            setState(() => _stage = 'Đang cập nhật GPS…');
            gps = await _gps.current();
          }
        }
      }
      if (!mounted) return;
      _pending = {
        'challenge_id': challenge['id'],
        'images': images,
        'consent': purpose == 'enroll',
        'gps': ?gps,
        'location_key': ?locationKey,
      };
      await _send();
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _error = 'GPS phản hồi chậm. Hãy ra vị trí thoáng và thử lại.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Chưa hoàn tất chấm công. Kiểm tra quyền camera, vị trí và kết nối rồi thử lại.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _stage = null;
        });
      }
    }
  }

  Future<void> _send() async {
    if (_pending == null) return;
    setState(() => _stage = 'Máy chủ đang đối chiếu khuôn mặt và xác nhận…');
    try {
      final result = await _repository.complete(_pending!);
      _pending = null;
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result['message'] as String)));
      await _load();
    } on ApiFailure catch (e) {
      if (e.statusCode != null && e.statusCode! >= 400 && e.statusCode! < 500) {
        _pending = null;
      }
      rethrow;
    }
  }

  Future<void> _retry() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _send();
    } on ApiFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _stage = null;
        });
      }
    }
  }

  String _stamp(dynamic raw) => raw == null
      ? '—'
      : DateTime.parse(raw as String).toLocal().toString().substring(0, 16);
  @override
  Widget build(BuildContext context) {
    final data = _data,
        face = data?['face'] as Map<String, dynamic>?,
        store = data?['store'] as Map<String, dynamic>?,
        plan = data?['plan'] as Map<String, dynamic>?,
        record = data?['record'] as Map<String, dynamic>?;
    final faceStatus = face?['status'] as String?;
    final canEnroll = faceStatus != 'pending';
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chấm công GPS & khuôn mặt'),
          automaticallyImplyLeading: !_busy,
          actions: [
            IconButton(
              tooltip: 'Tải lại',
              onPressed: _busy ? null : _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _busy ? () async {} : _load,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (_loading) const LinearProgressIndicator(),
              if (!_supported)
                const AppCard(
                  child: Text(
                    'Dùng APK Android để lấy GPS và chụp khuôn mặt trực tiếp. Trên Web bạn có thể xem trạng thái và bảng công.',
                  ),
                ),
              if (data != null) ...[
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (data['is_manager'] == true) ...[
                        Text(
                          'Địa điểm được phép chấm công',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        for (final place in (data['locations'] as List? ?? []))
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              '${place['kind'] == 'office' ? 'Văn phòng' : 'Điểm bán'} • ${place['name']} (${place['attendance_radius_meters']} m)',
                            ),
                          ),
                        const Text(
                          'Có thể vào và ra ca ở hai địa điểm khác nhau trong phạm vi được cấp quyền.',
                        ),
                      ] else ...[
                        Text(
                          store?['name'] as String? ?? '',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          'Bán kính chấm công: ${store?['attendance_radius_meters'] ?? 100} m',
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        plan == null
                            ? 'Chưa có ca được duyệt'
                            : plan['shift_label'] as String,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (plan != null)
                        Text(
                          '${_stamp(plan['starts_at'])} → ${_stamp(plan['ends_at'])}',
                        ),
                      const SizedBox(height: 12),
                      Text('Vào ca: ${_stamp(record?['check_in'])}'),
                      Text('Ra ca: ${_stamp(record?['check_out'])}'),
                      if (record?['check_in_location']?['name'] != null)
                        Text(
                          'Vào tại: ${record!['check_in_location']['name']}',
                        ),
                      if (record?['check_out_location']?['name'] != null)
                        Text(
                          'Ra tại: ${record!['check_out_location']['name']}',
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Hồ sơ khuôn mặt',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(switch (faceStatus) {
                        'approved' => 'Đã xác minh',
                        'pending' =>
                          data['is_manager'] == true
                              ? 'Chờ giám đốc xác minh'
                              : 'Chờ quản lý xác minh',
                        'rejected' => 'Hồ sơ bị từ chối',
                        'revoked' => 'Cần đăng ký lại',
                        _ => 'Chưa đăng ký',
                      }),
                      if (face?['latest']?['review_note'] != '' &&
                          face?['latest']?['review_note'] != null)
                        Text(face!['latest']['review_note'] as String),
                      if (canEnroll)
                        TextButton.icon(
                          key: const Key('attendance-enroll'),
                          onPressed: _supported && !_busy
                              ? () => _perform('enroll')
                              : null,
                          icon: const Icon(Icons.face_outlined),
                          label: Text(
                            face?['approved_id'] == null
                                ? 'Đăng ký khuôn mặt'
                                : 'Đăng ký lại khuôn mặt',
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                if (data['blocked_reason'] != null)
                  Text(data['blocked_reason'] as String),
                if (data['action'] != null)
                  FilledButton.icon(
                    key: const Key('attendance-real-submit'),
                    onPressed: _supported && !_busy
                        ? () => _perform(data['action'] as String)
                        : null,
                    icon: const Icon(Icons.fingerprint),
                    label: Text(
                      data['action'] == 'in'
                          ? 'Xác thực vào ca'
                          : 'Xác thực ra ca',
                    ),
                  ),
              ],
              if (_stage != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(_stage!)),
                    ],
                  ),
                ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (_pending != null && !_busy)
                OutlinedButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Thử gửi lại kết quả'),
                ),
              const SizedBox(height: 20),
              const Text(
                'Vị trí chỉ được lấy khi bạn chấm công. Giờ ghi nhận do máy chủ quyết định. Nếu gặp lỗi GPS hoặc xác thực, hãy gửi đơn bổ sung check in/out cho quản lý.',
              ),
              if (_supported)
                TextButton(
                  onPressed: _busy ? null : () => Geolocator.openAppSettings(),
                  child: const Text('Mở cài đặt quyền ứng dụng'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
