import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/alert_store.dart';
import '../models/app_settings.dart';
import 'ble_service.dart';
import 'notification_service.dart';

// 위험 장소 1곳
class Hotspot {
  const Hotspot({
    required this.lat,
    required this.lng,
    required this.count,
    this.isDemo = false,
  });

  final double lat;
  final double lng;
  final int count;      // 이 근처에서 받은 경고 수
  final bool isDemo;    // 시연 버튼으로 직접 등록한 곳인지

  // 장소를 구분하는 이름표 (소수 4자리 ≈ 11m)
  String get key => '${lat.toStringAsFixed(4)},${lng.toStringAsFixed(4)}';
}

// 알림 제외 구역 1곳 (사용자가 지도에서 지정)
class QuietZone {
  const QuietZone({
    required this.lat,
    required this.lng,
    this.name,
    this.radius = LocationService.quietRadius,
  });

  final double lat;
  final double lng;
  final String? name; // 장소 이름이나 주소 (못 찾으면 없음)
  final double radius; // 반경(m)

  bool contains(double lat, double lng) =>
      Geolocator.distanceBetween(lat, lng, this.lat, this.lng) <= radius;
}

// 위치 사용 상태
enum LocStatus {
  unknown, // 아직 확인 전
  off,     // 폰의 위치 서비스가 꺼져 있음
  denied,  // 위치 권한 거부
  ok,      // 사용 가능
}

// 위치 담당: 경고 위치 기록 + 위험 장소 계산 + 다시 갔을 때 선경고
class LocationService {
  // ── 기준값 (발표 전에 바꿔도 됨) ──
  static const hotspotRadius = 30.0; // 이 반경(m) 안의 경고를 한 장소로 묶음
  static const minVisits = 3;        // 같은 장소를 이만큼 '따로따로' 지나며 경고를 받으면 위험 장소
  static const visitGap = Duration(minutes: 10); // 이 시간 이상 떨어진 경고만 새 방문으로 셈 (연달아 온 경고는 한 번)
  static const enterRadius = 30.0;   // 위험 장소에 이만큼 가까워지면 선경고
  static const leaveRadius = 50.0;   // 이만큼 멀어지면 '벗어남' (다음에 다시 들어오면 또 경고)
  static const cooldown = Duration(minutes: 10); // 같은 장소는 10분에 1번만 경고
  static const quietRadius = 100.0;    // 알림 제외 구역 기본 반경(m)
  static const quietRadiusMin = 50.0;  // 이보다 작으면 GPS 오차 때문에 안에 있어도 밖으로 판단할 수 있음
  static const quietRadiusMax = 300.0;

  // 화면이 지켜볼 값
  static final status = ValueNotifier<LocStatus>(LocStatus.unknown);
  static final hotspots = ValueNotifier<List<Hotspot>>([]);
  static final nearest = ValueNotifier<double?>(null); // 가장 가까운 위험 장소까지 거리(m)
  static final position = ValueNotifier<Position?>(null); // 내 현재 위치 (지도용)
  static final quietZones = ValueNotifier<List<QuietZone>>([]); // 알림 제외 구역

  // 마지막으로 받은 내 위치 (경고 기록할 때 바로 꺼내 씀)
  static Position? _last;
  static double? get lat => _last?.latitude;
  static double? get lng => _last?.longitude;

  static StreamSubscription<Position>? _sub;
  static bool _initialized = false;

  static List<Hotspot> _demoSpots = [];
  static final Set<String> _known = {};   // 이미 알고 있는 위험 장소
  static final Set<String> _inside = {};  // 지금 안에 들어와 있는 위험 장소
  static final Map<String, DateTime> _lastWarned = {};

  static const _demoKey = 'demo_hotspots';
  static const _quietKey = 'quiet_zones';

  // 앱 시작 후 한 번
  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    await _loadDemo();
    await _loadQuiet();
    AlertStore.alerts.addListener(_recompute); // 경고가 추가되면 위험 장소 다시 계산
    _recompute();
    await start();
  }

  // 권한 확인 + 위치 지켜보기 시작
  static Future<void> start() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      status.value = LocStatus.off;
      debugPrint('📍 폰의 위치 서비스가 꺼져 있어요');
      return;
    }

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission(); // 허용 팝업 (처음 한 번)
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      status.value = LocStatus.denied;
      debugPrint('📍 위치 권한이 없어요');
      return;
    }
    status.value = LocStatus.ok;

    _last = await Geolocator.getLastKnownPosition();
    position.value = _last;

    await _sub?.cancel();
    _sub = Geolocator.getPositionStream(
      locationSettings: AppleSettings(
        accuracy: LocationAccuracy.best,
        distanceFilter: 5,                       // 5m 움직일 때마다 새 위치
        activityType: ActivityType.fitness,      // 걷기용
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,    // 홈 화면으로 나가도 계속
        showBackgroundLocationIndicator: true,   // 그동안 상단에 파란 표시 (iOS 규칙)
      ),
    ).listen(
      _onPosition,
      onError: (e) => debugPrint('📍 위치 오류: $e'),
    );
    debugPrint('📍 위치 지켜보기 시작');
  }

  static void _onPosition(Position p) {
    _last = p;
    position.value = p;
    _check();
  }

  // ── 위험 장소 계산 ──
  // 최근 30일 경고를 오래된 것부터 보면서, 30m 안에 있는 것끼리 묶음
  // (묶음의 중심 = 처음 경고가 난 자리 → 중심이 흔들리지 않음)
  static void _recompute() {
    final limit = DateTime.now().subtract(const Duration(days: 30));
    final located = AlertStore.alerts.value
        .where((a) => a.hasLocation && a.time.isAfter(limit))
        .toList()
      ..sort((a, b) => a.time.compareTo(b.time));

    final centers = <List<double>>[];
    final counts = <int>[];                 // 경고 전체 개수 (표시용)
    final visits = <int>[];                 // 방문 횟수 (위험 장소 판단용)
    final lastVisit = <DateTime>[];         // 그 장소에서 마지막으로 센 경고 시각
    for (final a in located) {
      var found = -1;
      for (var i = 0; i < centers.length; i++) {
        final d = Geolocator.distanceBetween(a.lat!, a.lng!, centers[i][0], centers[i][1]);
        if (d <= hotspotRadius) {
          found = i;
          break;
        }
      }
      if (found == -1) {
        centers.add([a.lat!, a.lng!]);
        counts.add(1);
        visits.add(1);
        lastVisit.add(a.time);
      } else {
        counts[found]++;
        // 지난 경고와 충분히 떨어져 있어야 새 방문으로 셈 (한 번 지나가며 연달아 온 경고는 한 번)
        if (a.time.difference(lastVisit[found]) >= visitGap) {
          visits[found]++;
        }
        lastVisit[found] = a.time;
      }
    }

    final list = <Hotspot>[
      for (var i = 0; i < centers.length; i++)
        if (visits[i] >= minVisits)
          Hotspot(lat: centers[i][0], lng: centers[i][1], count: counts[i]),
      ..._demoSpots,
    ];

    // 새로 생긴 위험 장소에 '이미 서 있는' 경우엔 바로 경고하지 않음
    // (그 자리에서 경고를 받아서 생긴 장소이므로) → 벗어났다가 다시 오면 경고
    final p = _last;
    for (final h in list) {
      if (_known.contains(h.key)) continue;
      _known.add(h.key);
      if (p != null &&
          Geolocator.distanceBetween(p.latitude, p.longitude, h.lat, h.lng) <= enterRadius) {
        _inside.add(h.key);
      }
    }

    hotspots.value = list;
    debugPrint('📍 위험 장소 ${list.length}곳');
    _check();
  }

  // ── 내 위치와 위험 장소 비교 ──
  static void _check() {
    final p = _last;
    if (p == null) return;

    double? best;
    for (final h in hotspots.value) {
      final d = Geolocator.distanceBetween(p.latitude, p.longitude, h.lat, h.lng);
      if (best == null || d < best) best = d;

      if (d <= enterRadius) {
        if (!_inside.contains(h.key)) {
          _inside.add(h.key);
          _preWarn(h, d);
        }
      } else if (d > leaveRadius) {
        _inside.remove(h.key); // 충분히 멀어짐 → 다음에 들어오면 다시 경고
      }
    }
    nearest.value = best;
  }

  // ── 선경고 ──
  static void _preWarn(Hotspot h, double distance) {
    if (!AppSettings.isOn.value) return; // 안전 지킴이를 꺼 두었으면 안 함
    // 제외 구역 안에서는 선경고만 안 함 (히퍼가 장애물을 보고 주는 경고는 그대로)
    final me = _last;
    if (me != null && quietZones.value.any((z) => z.contains(me.latitude, me.longitude))) return;
    final last = _lastWarned[h.key];
    if (last != null && DateTime.now().difference(last) < cooldown) return;
    _lastWarned[h.key] = DateTime.now();

    debugPrint('📍 위험 장소 접근 (${distance.round()}m) → 선경고');
    BleService.sendPreWarn(); // 히퍼 진동 [13] (보드가 아직 처리 안 하면 무시됨)

    if (AppSettings.phoneAlert.value) {
      NotificationService.showAlert(
        title: '📍 자주 경고가 난 곳이에요',
        body: h.isDemo
            ? '이 근처는 위험 장소로 등록되어 있어요 · 고개를 들고 걸어 주세요'
            : '최근 이 근처에서 경고 ${h.count}번 · 고개를 들고 걸어 주세요',
      );
    }
  }

  // ── 알림 제외 구역 ──
  static Future<void> addQuietZone(
    double lat,
    double lng, {
    String? name,
    double radius = quietRadius,
  }) async {
    quietZones.value = [
      ...quietZones.value,
      QuietZone(lat: lat, lng: lng, name: name, radius: radius),
    ];
    await _saveQuiet();
  }

  static Future<void> removeQuietZone(QuietZone zone) async {
    quietZones.value = quietZones.value.where((z) => z != zone).toList();
    await _saveQuiet();
  }

  static Future<void> _saveQuiet() async {
    final prefs = await SharedPreferences.getInstance();
    final text = jsonEncode(
      quietZones.value
          .map((z) => {'lat': z.lat, 'lng': z.lng, 'name': z.name, 'radius': z.radius})
          .toList(),
    );
    await prefs.setString(_quietKey, text);
  }

  static Future<void> _loadQuiet() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_quietKey);
    if (saved == null) return;
    final list = jsonDecode(saved) as List;
    quietZones.value = list
        .map((e) => QuietZone(
              lat: (e['lat'] as num).toDouble(),
              lng: (e['lng'] as num).toDouble(),
              name: e['name'] as String?,
              radius: (e['radius'] as num?)?.toDouble() ?? quietRadius, // 예전에 만든 구역은 100m
            ))
        .toList();
  }

  // ── 시연용 ──
  // 지금 위치를 위험 장소로 등록
  static Future<bool> addDemoSpotHere() async {
    Position? p = _last;
    try {
      p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 10),
        ),
      );
      _last = p;
    } catch (_) {
      // 10초 안에 못 받으면 마지막 위치 사용
    }
    if (p == null) return false;

    _demoSpots = [
      ..._demoSpots,
      Hotspot(lat: p.latitude, lng: p.longitude, count: 0, isDemo: true),
    ];
    await _saveDemo();
    _recompute();
    debugPrint('📍 시연용 위험 장소 등록: ${p.latitude}, ${p.longitude}');
    return true;
  }

  // 등록한 시연 장소 전부 지우기
  static Future<void> clearDemoSpots() async {
    _demoSpots = [];
    await _saveDemo();
    _known.clear();
    _inside.clear();
    _lastWarned.clear();
    _recompute();
  }

  // 경고 기록 + 등록한 장소 전부 지우기 (시연 전 초기화)
  static Future<void> resetAll() async {
    _demoSpots = [];
    await _saveDemo();
    _known.clear();
    _inside.clear();
    _lastWarned.clear();
    await AlertStore.clear(); // → 목록이 바뀌면서 위험 장소도 자동으로 다시 계산
    _recompute();
  }

  // 걷지 않고 선경고 배너 모양만 확인
  static Future<void> testPreWarn() {
    return NotificationService.showAlert(
      title: '📍 자주 경고가 난 곳이에요',
      body: '최근 이 근처에서 경고 3번 · 고개를 들고 걸어 주세요',
    );
  }

  static Future<void> _saveDemo() async {
    final prefs = await SharedPreferences.getInstance();
    final text = jsonEncode(_demoSpots.map((h) => {'lat': h.lat, 'lng': h.lng}).toList());
    await prefs.setString(_demoKey, text);
  }

  static Future<void> _loadDemo() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_demoKey);
    if (saved == null) return;
    final list = jsonDecode(saved) as List;
    _demoSpots = list
        .map((e) => Hotspot(
              lat: (e['lat'] as num).toDouble(),
              lng: (e['lng'] as num).toDouble(),
              count: 0,
              isDemo: true,
            ))
        .toList();
  }
}
