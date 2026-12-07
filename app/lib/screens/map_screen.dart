import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../models/alert_item.dart';
import '../models/alert_store.dart';
import '../services/location_service.dart';

// 지도 탭: 위험 장소(빨간 원) + 경고가 난 자리(점) + 내 위치(파란 점)
class MapScreen extends StatefulWidget {
  const MapScreen({super.key});

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  final controller = MapController();

  // 위치를 아직 모를 때 처음 보여줄 곳 (중앙대 근처)
  static const fallback = LatLng(37.5045, 126.9569);

  LatLng startCenter() {
    final p = LocationService.position.value;
    if (p != null) return LatLng(p.latitude, p.longitude);
    final spots = LocationService.hotspots.value;
    if (spots.isNotEmpty) return LatLng(spots.first.lat, spots.first.lng);
    return fallback;
  }

  void goToMe() {
    final p = LocationService.position.value;
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('내 위치를 아직 못 받았어요. 위치 권한을 확인해 주세요')),
      );
      return;
    }
    controller.move(LatLng(p.latitude, p.longitude), 17);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: const Text('지도'),
        backgroundColor: const Color(0xFFF2F2F7),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([
          LocationService.hotspots,
          LocationService.position,
          AlertStore.alerts,
        ]),
        builder: (context, _) {
          final spots = LocationService.hotspots.value;
          final me = LocationService.position.value;
          final located = AlertStore.alerts.value.where((a) => a.hasLocation).toList();

          return Stack(
            children: [
              FlutterMap(
                mapController: controller,
                options: MapOptions(
                  initialCenter: startCenter(),
                  initialZoom: 17,
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'app',
                    // 고해상도 화면(아이폰)에서 글자가 뭉개지지 않게
                    retinaMode: RetinaMode.isHighDensity(context),
                  ),
                  // 위험 장소: 반경 30m 원 (직접 등록한 곳은 주황)
                  CircleLayer(
                    circles: [
                      for (final h in spots)
                        CircleMarker(
                          point: LatLng(h.lat, h.lng),
                          radius: LocationService.enterRadius,
                          useRadiusInMeter: true,
                          color: (h.isDemo ? Colors.orange : Colors.red).withValues(alpha: 0.25),
                          borderColor: h.isDemo ? Colors.orange : Colors.red,
                          borderStrokeWidth: 2,
                        ),
                    ],
                  ),
                  // 경고가 난 자리 (작은 점)
                  MarkerLayer(
                    markers: [
                      for (final a in located) _alertDot(a),
                      if (me != null)
                        Marker(
                          point: LatLng(me.latitude, me.longitude),
                          width: 22,
                          height: 22,
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF1F4FD1),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                              boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 6)],
                            ),
                          ),
                        ),
                    ],
                  ),
                  const RichAttributionWidget(
                    alignment: AttributionAlignment.bottomLeft, // 오른쪽 아래 '내 위치' 버튼과 안 겹치게
                    attributions: [TextSourceAttribution('© OpenStreetMap contributors')],
                  ),
                ],
              ),
              // 위쪽 안내 카드
              Positioned(
                top: 12,
                left: 16,
                right: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 10)],
                  ),
                  child: Text(
                    spots.isEmpty
                        ? '아직 위험 장소가 없어요 · 같은 곳에서 경고 3번 → 빨간 원'
                        : '위험 장소 ${spots.length}곳 · 경고 위치 ${located.length}개',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
              // 내 위치로 가기
              Positioned(
                right: 16,
                bottom: 120,
                child: FloatingActionButton.small(
                  heroTag: 'goToMe',
                  onPressed: goToMe,
                  child: const Icon(Icons.my_location),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Marker _alertDot(AlertItem a) {
    final color = a.isDanger ? const Color(0xFFD9480F) : const Color(0xFF8E8E93);
    return Marker(
      point: LatLng(a.lat!, a.lng!),
      width: 10,
      height: 10,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1),
        ),
      ),
    );
  }
}
