import 'dart:convert';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/capture_cleanup.dart';

typedef FaceCapture =
    Future<List<String>?> Function(BuildContext context, List<String> poses);

Future<List<String>?> captureFace(BuildContext context, List<String> poses) =>
    Navigator.push<List<String>>(
      context,
      MaterialPageRoute(builder: (_) => FaceCaptureView(poses: poses)),
    );

class FaceCaptureView extends StatefulWidget {
  const FaceCaptureView({super.key, required this.poses});
  final List<String> poses;
  @override
  State<FaceCaptureView> createState() => _FaceCaptureViewState();
}

class _FaceCaptureViewState extends State<FaceCaptureView>
    with WidgetsBindingObserver {
  CameraController? _camera;
  final _images = <String>[];
  bool _busy = false;
  String? _error;
  int _generation = 0;
  bool _initializing = false;
  Future<void> _releasing = Future<void>.value();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initialize();
  }

  Future<void> _initialize() async {
    if (_initializing) return;
    _initializing = true;
    final generation = ++_generation;
    setState(() => _error = null);
    CameraController? next;
    try {
      await _releasing;
      final cameras = await availableCameras();
      final front = cameras
          .where((c) => c.lensDirection == CameraLensDirection.front)
          .firstOrNull;
      if (front == null) {
        throw CameraException(
          'no-front-camera',
          'Không tìm thấy camera trước.',
        );
      }
      next = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await next.initialize();
      await next.lockCaptureOrientation(DeviceOrientation.portraitUp);
      if (!mounted || generation != _generation) {
        await next.dispose();
        return;
      }
      setState(() => _camera = next);
    } catch (e) {
      await next?.dispose();
      if (mounted && generation == _generation) {
        setState(
          () => _error = e is CameraException && e.code.contains('Denied')
              ? 'Hãy cấp quyền camera trong Cài đặt ứng dụng rồi mở lại.'
              : 'Chưa mở được camera trước. Hãy đóng ứng dụng đang dùng camera rồi thử lại.',
        );
      }
    } finally {
      _initializing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      if (_camera == null) return;
      _generation++;
      final old = _camera;
      _camera = null;
      _releasing = old?.dispose() ?? Future<void>.value();
      _images.clear();
      if (mounted) setState(() => _busy = false);
    } else if (state == AppLifecycleState.resumed && _camera == null) {
      _initialize();
    }
  }

  @override
  void dispose() {
    _generation++;
    WidgetsBinding.instance.removeObserver(this);
    _camera?.dispose();
    _images.clear();
    super.dispose();
  }

  Future<void> _take() async {
    final camera = _camera;
    if (_busy || camera == null || !camera.value.isInitialized) return;
    final generation = _generation;
    setState(() => _busy = true);
    XFile? file;
    try {
      file = await camera.takePicture();
      final data = await file.readAsBytes();
      if (!mounted || generation != _generation) return;
      _images.add(base64Encode(data));
      if (_images.length == widget.poses.length) {
        Navigator.pop(context, List<String>.of(_images));
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 800));
    } catch (_) {
      if (mounted) setState(() => _error = 'Chưa chụp được ảnh. Hãy thử lại.');
    } finally {
      if (file != null) await deleteCapture(file.path);
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pose = widget.poses[_images.length.clamp(0, widget.poses.length - 1)];
    final prompt = switch (pose) {
      'turn' => 'Quay mặt nhẹ sang một bên',
      'opposite' => 'Quay mặt sang bên còn lại',
      _ => 'Nhìn thẳng vào camera',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Xác thực khuôn mặt')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: _camera?.value.isInitialized == true
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: AspectRatio(
                          aspectRatio: 3 / 4,
                          child: CameraPreview(_camera!),
                        ),
                      )
                    : _error != null
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!),
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Bước ${(_images.length + 1).clamp(1, widget.poses.length)}/${widget.poses.length}: $prompt',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Đủ sáng, tháo khẩu trang, chỉ một người trong khung hình. Chụp trực tiếp theo từng hướng dẫn.',
                  ),
                  if (_error != null && _camera != null)
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy || _camera == null ? null : _take,
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: Text(_busy ? 'Đang chụp…' : 'Chụp ảnh'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
