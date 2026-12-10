import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../models/alert_item.dart';
import '../models/alert_store.dart';
import '../services/location_service.dart';
import '../services/place_search.dart';
import 'place_search_sheet.dart';

// 지도 탭: 위험 장소(빨간 원) + 알림 제외 구역(초록 원) + 경고가 난 자리(점) + 내 위치(파란 점)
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

  // ── 만들기 전 미리보기 ──
  LatLng? draft;          // 미리보기 중인 구역의 중심 (null이면 미리보기 아님)
  String? draftName;
  double draftRadius = LocationService.quietRadius;
  bool saving = false;

  void startPreview(LatLng point, {String? name}) {
    controller.move(point, 15.8); // 가장 큰 원(300m)도 화면에 들어오는 크기
    setState(() {
      draft = point;
      draftName = name;
      draftRadius = LocationService.quietRadius;
    });
  }

  Future<void> saveDraft() async {
    final point = draft!;
    final radius = draftRadius;
    setState(() => saving = true);
    // 목록에서 어딘지 알아볼 수 있게 주소를 같이 저장
    final name = draftName ?? await findAddress(point.latitude, point.longitude);
    await LocationService.addQuietZone(point.latitude, point.longitude, name: name, radius: radius);
    if (!mounted) return;
    setState(() {
      draft = null;
      saving = false;
    });
  }

  // 지도를 길게 누르면: 제외 구역 안이면 삭제할지 묻고, 밖이면 미리보기를 시작
  Future<void> onLongPress(LatLng point) async {
    if (saving) return;
    // 미리보기 중에 다시 길게 누르면 위치만 옮김
    if (draft != null) {
      setState(() {
        draft = point;
        draftName = null;
      });
      return;
    }
    final zone = LocationService.quietZones.value
        .where((z) => z.contains(point.latitude, point.longitude))
        .firstOrNull;
    if (zone == null) {
      startPreview(point);
    } else if (await confirmDelete()) {
      await LocationService.removeQuietZone(zone);
    }
  }

  // '제외 구역' 버튼: 만든 구역 보기·삭제, 주소 검색 → 지도를 그곳으로 옮기고 → 미리보기
  Future<void> addZoneBySearch() async {
    final place = await showModalBottomSheet<Place>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,      // 키보드가 올라와도 상태바를 덮지 않게
      useRootNavigator: true, // 하단바 위로 올라오게
      showDragHandle: true,
      builder: (_) => const PlaceSearchSheet(),
    );
    if (place == null || !mounted) return;

    startPreview(LatLng(place.lat, place.lng), name: place.name);
  }

  Future<bool> confirmDelete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('알림 제외 구역 삭제'),
        content: const Text('이 구역을 지우면 위험 장소 미리 알림을 다시 받아요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('삭제')),
        ],
      ),
    );
    return ok == true;
  }

  // 아래쪽 반경 고르기 패널 (슬라이더를 움직이면 지도의 원이 같이 바뀜)
  Widget radiusPanel() {
    const min = LocationService.quietRadiusMin;
    const max = LocationService.quietRadiusMax;
    return Material(
      color: Colors.white,
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              draftName ?? '지도에서 고른 곳',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 2),
            Text(
              '반경 ${draftRadius.round()}m 안에서는 미리 알림을 보내지 않아요',
              style: const TextStyle(fontSize: 12, color: Color(0xFF5F5F5A)),
            ),
            Slider(
              value: draftRadius,
              min: min,
              max: max,
              divisions: (max - min) ~/ 10, // 10m 단위
              label: '${draftRadius.round()}m',
              onChanged: saving ? null : (v) => setState(() => draftRadius = v.roundToDouble()),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: saving ? null : () => setState(() => draft = null),
                  child: const Text('취소'),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: saving ? null : saveDraft, child: const Text('만들기')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool expanded = false;   // 위쪽 카드가 펼쳐져 있는지

  // 위험 장소 한 줄 (이동하면 카드를 접음)
  Widget spotTile(Hotspot h, int number, double? meters) {
    final color = h.isDemo ? Colors.orange : Colors.red;
    final kind = h.isDemo ? '직접 등록한 곳' : '경고 ${h.count}회';
    final far = meters == null
        ? ''
        : ' · 내 위치에서 ${meters < 1000 ? '${meters.round()}m' : '${(meters / 1000).toStringAsFixed(1)}km'}';
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: color.withValues(alpha: 0.15),
        child: Icon(Icons.warning_amber_rounded, size: 16, color: color),
      ),
      title: Text('위험 장소 $number', style: const TextStyle(fontSize: 14)),
      subtitle: Text('$kind$far', style: const TextStyle(fontSize: 12)),
      trailing: const Icon(Icons.chevron_right, size: 18),
      onTap: () {
        setState(() => expanded = false);
        controller.move(LatLng(h.lat, h.lng), 17.5);
      },
    );
  }

  // 위쪽 카드: 평소엔 한 줄 요약, 누르면 아래로 펼쳐져 위험 장소 목록이 나옴
  Widget topCard(List<Hotspot> spots, int locatedCount) {
    final me = LocationService.position.value;
    const dist = Distance();
    final items = [
      for (final h in spots)
        (
          spot: h,
          meters: me == null
              ? null
              : dist.as(LengthUnit.Meter, LatLng(me.latitude, me.longitude), LatLng(h.lat, h.lng)),
        ),
    ];
    if (me != null) {
      items.sort((a, b) => a.meters!.compareTo(b.meters!));   // 가까운 곳이 위로
    }
    final open = expanded && spots.isNotEmpty;

    return Material(
      color: Colors.white.withValues(alpha: 0.95),
      elevation: 4,
      shadowColor: const Color(0x44000000),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () {
                if (spots.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('아직 위험 장소가 없어요')),
                  );
                  return;
                }
                setState(() => expanded = !expanded);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            spots.isEmpty
                                ? '아직 위험 장소가 없어요 · 같은 곳에서 경고 3번 → 빨간 원'
                                : '위험 장소 ${spots.length}곳 · 경고 위치 $locatedCount개',
                            style: const TextStyle(fontSize: 13),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            '알림 제외 구역(초록 원)은 아래 버튼에서 관리해요',
                            style: TextStyle(fontSize: 11, color: Color(0xFF5F5F5A)),
                          ),
                        ],
                      ),
                    ),
                    if (spots.isNotEmpty)
                      Icon(open ? Icons.expand_less : Icons.expand_more, size: 20, color: const Color(0xFF5F5F5A)),
                  ],
                ),
              ),
            ),
            if (open) ...[
              const Divider(height: 1),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.35),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: items.length,
                  itemBuilder: (context, i) => spotTile(items[i].spot, i + 1, items[i].meters),
                ),
              ),
            ],
          ],
        ),
      ),
    );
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
          LocationService.quietZones,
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
                  onLongPress: (_, point) => onLongPress(point),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'app',
                    // 고해상도 화면(아이폰)에서 글자가 뭉개지지 않게
                    retinaMode: RetinaMode.isHighDensity(context),
                  ),
                  // 알림 제외 구역: 초록 원
                  CircleLayer(
                    circles: [
                      for (final z in LocationService.quietZones.value)
                        CircleMarker(
                          point: LatLng(z.lat, z.lng),
                          radius: z.radius,
                          useRadiusInMeter: true,
                          color: Colors.green.withValues(alpha: 0.18),
                          borderColor: Colors.green,
                          borderStrokeWidth: 2,
                        ),
                      // 미리보기 원
                      if (draft != null)
                        CircleMarker(
                          point: draft!,
                          radius: draftRadius,
                          useRadiusInMeter: true,
                          color: Colors.green.withValues(alpha: 0.3),
                          borderColor: Colors.green.shade800,
                          borderStrokeWidth: 3,
                        ),
                    ],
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
              // 위쪽 안내 카드 (누르면 아래로 펼쳐져 위험 장소 목록)
              Positioned(
                top: 12,
                left: 16,
                right: 16,
                child: topCard(spots, located.length),
              ),
              // 미리보기 중에는 아래 버튼 대신 반경 고르기 패널
              if (draft != null)
                Positioned(left: 16, right: 16, bottom: 112, child: radiusPanel()),
              // 알림 제외 구역 만들기 (왼쪽 아래 정보 버튼과 '내 위치' 버튼 사이)
              if (draft == null) Positioned(
                left: 0,
                right: 0,
                bottom: 124,
                child: Center(
                  child: SizedBox(
                    height: 40, // 옆의 '내 위치' 버튼과 같은 높이
                    child: FloatingActionButton.extended(
                      heroTag: 'quietZone',
                      onPressed: addZoneBySearch,
                      icon: const Icon(Icons.notifications_off_outlined, size: 18),
                      label: const Text('제외 구역'),
                      extendedPadding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
                ),
              ),
              // 내 위치로 가기
              if (draft == null) Positioned(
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
