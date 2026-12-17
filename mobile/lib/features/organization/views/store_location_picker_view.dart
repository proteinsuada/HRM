import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/hrm_api_client.dart';
import '../repositories/map_search_repository.dart';

class StoreLocationPickerView extends StatefulWidget {
  const StoreLocationPickerView({
    super.key,
    this.initialLocation,
    this.initialQuery = '',
    this.radiusMeters = 100,
    this.searchRepository,
    this.tileProvider,
    this.locationLabel = 'điểm bán',
  });
  final LatLng? initialLocation;
  final String initialQuery;
  final int radiusMeters;
  final MapSearchRepository? searchRepository;
  final TileProvider? tileProvider;
  final String locationLabel;

  @override
  State<StoreLocationPickerView> createState() =>
      _StoreLocationPickerViewState();
}

class _StoreLocationPickerViewState extends State<StoreLocationPickerView> {
  final _map = MapController();
  late final _query = TextEditingController(text: widget.initialQuery);
  late final _repository = widget.searchRepository ?? ApiMapSearchRepository();
  late LatLng? _selected = widget.initialLocation;
  List<MapPlace> _places = [];
  String? _error;
  bool _searching = false, _tileError = false;
  int _searchVersion = 0, _tileVersion = 0;

  @override
  void dispose() {
    _query.dispose();
    _map.dispose();
    if (widget.searchRepository == null &&
        _repository is ApiMapSearchRepository) {
      _repository.close();
    }
    super.dispose();
  }

  Future<void> _search() async {
    if (_searching) return;
    final query = _query.text.trim();
    if (query.length < 3) {
      setState(() => _error = 'Nhập ít nhất 3 ký tự để tìm địa chỉ.');
      return;
    }
    FocusScope.of(context).unfocus();
    final version = ++_searchVersion;
    setState(() {
      _searching = true;
      _places = [];
      _error = null;
    });
    try {
      final places = await _repository.search(query);
      if (!mounted || version != _searchVersion) return;
      setState(() {
        _places = places;
        if (places.isEmpty) {
          _error =
              'Không tìm thấy địa chỉ. Hãy ghi thêm tên thành phố hoặc chọn trên bản đồ.';
        }
      });
    } on ApiFailure catch (e) {
      if (mounted && version == _searchVersion) {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (mounted && version == _searchVersion) {
        setState(
          () => _error =
              'Chưa tìm được địa chỉ. Bạn vẫn có thể chọn trên bản đồ.',
        );
      }
    } finally {
      if (mounted && version == _searchVersion) {
        setState(() => _searching = false);
      }
    }
  }

  void _select(LatLng point, {bool move = false}) {
    FocusScope.of(context).unfocus();
    setState(() {
      _selected = LatLng(point.latitude, (point.longitude + 180) % 360 - 180);
      _places = [];
      _error = null;
      _searching = false;
      _searchVersion++;
    });
    if (move) _map.move(_selected!, 17);
  }

  void _tileFailed() {
    if (_tileError) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_tileError) setState(() => _tileError = true);
    });
  }

  Future<void> _openAttribution() async {
    try {
      if (await launchUrl(
        Uri.parse('https://www.openstreetmap.org/copyright'),
      )) {
        return;
      }
    } catch (_) {
      // Keep selecting the store location if the platform cannot open a link.
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Thông tin bản đồ: www.openstreetmap.org/copyright'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: Text('Chọn vị trí ${widget.locationLabel}')),
      body: Stack(
        children: [
          FlutterMap(
            key: const Key('store-location-map'),
            mapController: _map,
            options: MapOptions(
              initialCenter: widget.initialLocation ?? const LatLng(16, 106),
              initialZoom: widget.initialLocation == null ? 5 : 17,
              minZoom: 3,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
              ),
              onTap: (_, point) => _select(point),
            ),
            children: [
              TileLayer(
                key: ValueKey(_tileVersion),
                urlTemplate: const String.fromEnvironment(
                  'HRM_MAP_TILE_URL',
                  defaultValue:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                ),
                userAgentPackageName: 'com.minh.hrm.hrm_mobile',
                maxNativeZoom: 19,
                panBuffer: 0,
                tileProvider: widget.tileProvider,
                errorTileCallback: (_, _, _) => _tileFailed(),
              ),
              if (_selected case final point?) ...[
                CircleLayer(
                  circles: [
                    CircleMarker(
                      point: point,
                      radius: widget.radiusMeters.toDouble(),
                      useRadiusInMeter: true,
                      color: colors.primary.withValues(alpha: 0.15),
                      borderColor: colors.primary,
                      borderStrokeWidth: 2,
                    ),
                  ],
                ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: point,
                      width: 44,
                      height: 48,
                      alignment: Alignment.topCenter,
                      child: Icon(
                        Icons.location_pin,
                        key: const Key('store-location-pin'),
                        color: colors.primary,
                        size: 46,
                      ),
                    ),
                  ],
                ),
              ],
              Align(
                alignment: Alignment.bottomLeft,
                child: Material(
                  color: colors.surface.withValues(alpha: 0.95),
                  child: InkWell(
                    onTap: _openAttribution,
                    child: const Padding(
                      padding: EdgeInsets.all(5),
                      child: Text(
                        '© OpenStreetMap contributors',
                        style: TextStyle(fontSize: 11),
                        textScaler: TextScaler.noScaling,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Material(
              elevation: 3,
              borderRadius: BorderRadius.circular(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: TextField(
                      key: const Key('store-location-search'),
                      controller: _query,
                      maxLength: 200,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        counterText: '',
                        labelText: 'Tìm địa chỉ, tên ${widget.locationLabel}',
                        hintText: 'Thêm quận/huyện, thành phố để tìm chính xác',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          key: const Key('store-location-search-submit'),
                          tooltip: 'Tìm địa chỉ',
                          onPressed: _searching ? null : _search,
                          icon: _searching
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.arrow_forward),
                        ),
                      ),
                      onSubmitted: (_) => _search(),
                      onChanged: (_) => setState(() {
                        _searchVersion++;
                        _searching = false;
                        _places = [];
                        _error = null;
                      }),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Text(
                        _error!,
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  if (_places.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: MediaQuery.sizeOf(context).height * 0.25,
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        itemCount: _places.length,
                        itemBuilder: (_, index) {
                          final place = _places[index];
                          return ListTile(
                            key: ValueKey('store-location-result-$index'),
                            leading: const Icon(Icons.place_outlined),
                            title: Text(
                              place.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              place.address,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => _select(
                              LatLng(place.latitude, place.longitude),
                              move: true,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: 36,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: null,
                  tooltip: 'Phóng to',
                  onPressed: () => _map.move(
                    _map.camera.center,
                    (_map.camera.zoom + 1).clamp(3, 19),
                  ),
                  child: const Icon(Icons.add),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: null,
                  tooltip: 'Thu nhỏ',
                  onPressed: () => _map.move(
                    _map.camera.center,
                    (_map.camera.zoom - 1).clamp(3, 19),
                  ),
                  child: const Icon(Icons.remove),
                ),
              ],
            ),
          ),
          if (_tileError)
            Positioned(
              left: 12,
              right: 68,
              bottom: 36,
              child: Material(
                elevation: 2,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Bản đồ chưa tải đủ. Kiểm tra kết nối Internet.',
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _tileError = false;
                          _tileVersion++;
                        }),
                        child: const Text('Tải lại bản đồ'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _selected == null
                    ? 'Chạm vào bản đồ để đặt ghim ${widget.locationLabel}.'
                    : '${_selected!.latitude.toStringAsFixed(6)}, ${_selected!.longitude.toStringAsFixed(6)}',
                key: const Key('store-location-coordinates'),
              ),
              Text(
                'Bán kính chấm công: ${widget.radiusMeters} m',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const Key('store-location-confirm'),
                onPressed: _selected == null
                    ? null
                    : () => Navigator.pop(context, _selected),
                icon: const Icon(Icons.check),
                label: const Text('Chọn vị trí này'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
