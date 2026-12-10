import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../models/alert_item.dart';
import '../models/alert_store.dart';
import '../models/app_settings.dart';
import 'notification_service.dart';
import 'location_service.dart';
import 'usage_service.dart';

// 히퍼와의 블루투스 연결 담당
// 메시지 약속표: claude/hipper_BLE_약속표_보드구현.md

// 연결 상태 3가지
enum BleLink {
  disconnected, // 연결 안 됨
  connecting, // 연결하는 중
  connected, // 연결됨
}

class BleService {
  // 히퍼의 주소(UUID) — 약속표와 같아야 함
  static final serviceUuid = Guid('6E400001-B5A3-F393-E0A9-E50E24DCCA9E');
  static final writeUuid = Guid('6E400002-B5A3-F393-E0A9-E50E24DCCA9E'); // 앱 → 히퍼
  static final notifyUuid = Guid('6E400003-B5A3-F393-E0A9-E50E24DCCA9E'); // 히퍼 → 앱

  // 연결 상태 (화면이 지켜볼 값)
  static final link = ValueNotifier<BleLink>(BleLink.disconnected);

  static BluetoothDevice? _device;
  static String? get connectedId => _device?.remoteId.str;
  static BluetoothCharacteristic? _writeChar;
  static StreamSubscription? _notifySub;
  static StreamSubscription? _stateSub;

  static bool _initialized = false;
  static Timer? _ledTimer;

  // 연결을 "유지하고 싶은" 상태인지
  // true  = 연결됐던 적이 있고, 사용자가 직접 끊지 않음 → 끊기면 자동으로 다시 연결
  // false = 처음이거나, 사용자가 '연결 해제'를 누름 → 다시 연결하지 않음
  static bool _wantConnected = false;
  static BluetoothDevice? _lastDevice;   // 마지막으로 연결한 히퍼 (다시 연결할 때 씀)
  static bool _reconnecting = false;     // 다시 연결 반복이 이미 돌고 있는지 (두 번 돌지 않게)

  // 앱이 시작될 때 한 번: 설정이 바뀌면 자동으로 히퍼에 보내도록 연결해 둠
  static void init() {
    if (_initialized) return;
    _initialized = true;
    NotificationService.cancelWatch(); // 앱을 다시 열었으니 '앱이 꺼졌어요' 예약 알림은 필요 없음
    AppSettings.isOn.addListener(sendPower);
    AppSettings.phoneAlert.addListener(sendAlertMode);
    AppSettings.ledHue.addListener(() {
      // 슬라이더를 끄는 동안 계속 보내지 않게, 멈추고 0.3초 뒤에 한 번만
      _ledTimer?.cancel();
      _ledTimer = Timer(const Duration(milliseconds: 300), sendLedColor);
    });
    // 블루투스 연결 상태 → 화면에 보일 히퍼 상태로 바꾸기
    link.addListener(() {
      switch (link.value) {
        case BleLink.connected:
          AppSettings.deviceState.value = DeviceState.connected;
          break;
        case BleLink.connecting:
          // 갑자기 끊겨서 다시 붙는 중일 때만 '다시 연결 중' (처음 연결할 땐 그대로 '연결 안 됨')
          if (_wantConnected) {
            AppSettings.deviceState.value = DeviceState.reconnecting;
          }
          break;
        case BleLink.disconnected:
          AppSettings.deviceState.value =
              _wantConnected ? DeviceState.reconnecting : DeviceState.disconnected;
          AppSettings.battery.value = null;
          break;
      }
    });
  }

  // ── 검색 ──
  // 서비스 UUID로 걸러서 히퍼만 찾음 (주변 기기 수백 개 중 히퍼만 나옴)
  static Future<void> startScan() {
    return FlutterBluePlus.startScan(
      withServices: [serviceUuid],
      timeout: const Duration(seconds: 8),
    );
  }

  static Future<void> stopScan() => FlutterBluePlus.stopScan();

  static Stream<List<ScanResult>> get scanResults => FlutterBluePlus.onScanResults;
  static Stream<bool> get isScanning => FlutterBluePlus.isScanning;

  // ── 연결 ──
  static Future<void> connect(BluetoothDevice device) async {
    if (link.value != BleLink.disconnected) return;
    _lastDevice = device;
    link.value = BleLink.connecting;

    try {
      await FlutterBluePlus.stopScan(); // 연결 전에 검색 멈추기
      await device.connect(
        license: License.nonprofit, // 학교 프로젝트(교육 용도)라 무료 라이선스
        timeout: const Duration(seconds: 10),
      );
      _device = device;

      // 연결이 끊기는지 계속 지켜보기
      _stateSub = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _cleanup();
          NotificationService.cancelWatch(); // 앱은 살아 있으니 '앱이 꺼졌어요' 예약 알림은 취소
          // 사용자가 끊은 게 아니라 갑자기 끊겼으면 → 알림 + 자동으로 다시 연결 시도
          if (_wantConnected) {
            NotificationService.showAlert(
              title: '📵 히퍼와 연결이 끊겼어요',
              body: '히퍼를 가까이 두면 자동으로 다시 연결돼요',
            );
            _reconnectLoop();
          }
        }
      });

      // 히퍼가 가진 서비스 목록을 받아서, 쓸 통로 2개 찾기
      final services = await device.discoverServices();
      BluetoothCharacteristic? notifyChar;
      for (final s in services) {
        if (s.uuid != serviceUuid) continue;
        for (final c in s.characteristics) {
          if (c.uuid == writeUuid) _writeChar = c;
          if (c.uuid == notifyUuid) notifyChar = c;
        }
      }
      if (_writeChar == null || notifyChar == null) {
        throw Exception('히퍼의 통신 통로를 찾지 못했어요');
      }

      // 히퍼가 보내는 메시지 받기 시작 (알림 켜기)
      await notifyChar.setNotifyValue(true);
      _notifySub = notifyChar.onValueReceived.listen(handleData);

      _wantConnected = true;   // 연결 성공 → 이제부터 끊기면 다시 연결
      link.value = BleLink.connected;
      await _saveLast(device);

      // 연결 직후: 지금 설정을 히퍼에 보내기 (히퍼는 껐다 켜면 설정이 초기화되므로)
      await sendAllSettings();
      _armWatch(force: true); // 앱 꺼짐 감시 시작
    } catch (e) {
      // 연결 실패: 정리만 하고, 사용자가 끊은 것으로 치지는 않음 (다시 연결 반복이 계속되도록)
      try {
        await device.disconnect();
      } catch (_) {}
      _cleanup();
      rethrow; // 화면이 오류를 알 수 있게 다시 던짐
    }
  }

  // 갑자기 끊겼을 때: 3초마다 다시 연결을 시도 (연결되거나 사용자가 끊을 때까지)
  static Future<void> _reconnectLoop() async {
    if (_reconnecting) return; // 이미 돌고 있으면 하나 더 돌리지 않음
    _reconnecting = true;
    debugPrint('🔄 연결이 끊겨서 다시 연결을 시도해요');

    while (_wantConnected && link.value != BleLink.connected) {
      await Future.delayed(const Duration(seconds: 3));
      final device = _lastDevice;
      if (!_wantConnected || device == null) break;
      if (link.value != BleLink.disconnected) continue; // 다른 곳에서 연결 중이면 기다리기
      try {
        await connect(device);
        debugPrint('✅ 다시 연결됐어요');
      } catch (_) {
        // 아직 안 됨 → 3초 뒤 다시
      }
    }
    _reconnecting = false;
  }

  // 폰 블루투스가 켜질 때까지 기다리기 (앱을 막 켰을 땐 잠깐 '모름' 상태라서)
  static Future<bool> _waitForBluetooth() async {
    try {
      await FlutterBluePlus.adapterState
          .where((s) => s == BluetoothAdapterState.on)
          .first
          .timeout(const Duration(seconds: 5));
      return true;
    } catch (_) {
      return false; // 5초 안에 안 켜지면(꺼져 있거나 권한 거부) 포기
    }
  }
  // 마지막으로 연결한 히퍼 기억 (다음 실행 때 자동 연결용)
  static const _lastKey = 'last_device_id';

  static Future<void> _saveLast(BluetoothDevice d) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_lastKey, d.remoteId.str);
  }

  static Future<void> forgetLast() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_lastKey);
  }

  // 앱 시작 시: 기억해 둔 히퍼가 근처에 있으면 자동으로 연결
  // (찾을 때까지 최대 10번, 약 1분 반 동안 다시 찾음 → 보드를 나중에 켜도 붙음)
  static Future<void> autoConnect() async {
    if (link.value != BleLink.disconnected) return;
    final p = await SharedPreferences.getInstance();
    final id = p.getString(_lastKey);
    if (id == null) {
      debugPrint('🔎 기억해 둔 히퍼가 없어서 자동 연결 안 함 (기기 탭에서 연결해 주세요)');
      return;
    }
    if (!await _waitForBluetooth()) {
      debugPrint('🔎 블루투스가 꺼져 있어서 자동 연결 안 함');
      return;
    }

    for (var attempt = 1; attempt <= 10; attempt++) {
      if (link.value != BleLink.disconnected) return; // 그사이 연결됐으면 끝
      debugPrint('🔎 기억해 둔 히퍼 찾는 중… ($attempt/10)');

      // 먼저 '듣기'를 시작한 다음 검색을 켬
      // (검색을 먼저 켜면, 그 사이에 찾은 히퍼를 놓칠 수 있음)
      final found = FlutterBluePlus.onScanResults
          .map((l) => l.where((r) => r.device.remoteId.str == id).toList())
          .firstWhere((l) => l.isNotEmpty)
          .timeout(const Duration(seconds: 6));
      found.ignore(); // 못 찾았을 때의 오류를 '처리 안 된 오류'로 띄우지 않게

      try {
        await FlutterBluePlus.startScan(
          withServices: [serviceUuid],
          timeout: const Duration(seconds: 6),
        );
        final results = await found;
        await FlutterBluePlus.stopScan();
        debugPrint('🔎 찾았어요! 연결합니다');
        await connect(results.first.device);
        return;
      } catch (_) {
        // 이번엔 못 찾음 → 3초 쉬고 다시
        try {
          await FlutterBluePlus.stopScan();
        } catch (_) {}
        await Future.delayed(const Duration(seconds: 3));
      }
    }
    debugPrint('🔎 근처에서 히퍼를 못 찾았어요 (기기 탭에서 직접 연결 가능)');
  }
  // 사용자가 '연결 해제'를 눌렀을 때: 다시 연결하지 않음
  static Future<void> disconnect() async {
    _wantConnected = false;
    NotificationService.cancelWatch(); // 직접 끊었으니 '앱이 꺼졌어요' 알림 필요 없음
    try {
      await _device?.disconnect();
    } catch (_) {}
    _cleanup();
  }

  // 연결이 끝났을 때 정리
  static void _cleanup() {
    _notifySub?.cancel();
    _stateSub?.cancel();
    _notifySub = null;
    _stateSub = null;
    _writeChar = null;
    _device = null;
    link.value = BleLink.disconnected;
  }

  // ── 보내기: 앱 → 히퍼 ──
  static Future<void> send(List<int> bytes) async {
    final c = _writeChar;
    if (c == null || link.value != BleLink.connected) return;
    await c.write(bytes);
  }

  // 켜기/끄기 [10, 0/1]
  static Future<void> sendPower() {
    return _sendLogged([10, AppSettings.isOn.value ? 1 : 0]);
  }

  // 경고 방식 [11, 0/1] — 0 히퍼 진동만, 1 폰 알림도
  static Future<void> sendAlertMode() {
    return _sendLogged([11, AppSettings.phoneAlert.value ? 1 : 0]);
  }

  // 표시등 색 [12, R, G, B] — 앱의 색상값(0~360)을 RGB(0~255)로 바꿔서
  static Future<void> sendLedColor() {
    final color = HSVColor.fromAHSV(1, AppSettings.ledHue.value, 1, 1).toColor();
    int to255(double v) => (v * 255).round().clamp(0, 255).toInt();
    return _sendLogged([12, to255(color.r), to255(color.g), to255(color.b)]);
  }

  // 위험 장소 선경고 진동 [13] — 보드가 처리를 추가하면 히퍼가 진동함
  static Future<void> sendPreWarn() {
    return _sendLogged([13]);
  }

  // 설정 3개를 순서대로 전부
  static Future<void> sendAllSettings() async {
    await sendPower();
    await sendAlertMode();
    await sendLedColor();
  }

  // 보내고 로그 남기기 (연결 안 됐으면 보내지 않고 로그만 — 보드 없이 바이트 확인용)
  static Future<void> _sendLogged(List<int> bytes) async {
    if (link.value != BleLink.connected) {
      debugPrint('📤 (연결 안 됨, 안 보냄) 앱 → 히퍼: ${_hex(bytes)}');
      return;
    }
    debugPrint('📤 앱 → 히퍼: ${_hex(bytes)}');
    try {
      await send(bytes);
    } catch (e) {
      debugPrint('보내기 실패: $e');
    }
  }

  // ── 앱 꺼짐 감시 ──
  // 연결돼 있는 동안, 히퍼 신호가 올 때마다 "45초 뒤 '앱이 꺼졌어요' 알림" 예약을 계속 뒤로 미룸.
  // 앱이 강제 종료되면 더 이상 못 미루니까 → 45초 뒤 iOS가 대신 알림을 띄움.
  // (히퍼가 생존 신호 [4]를 10초마다 보내 줘야 앱이 살아 있을 때 잘못 울리지 않음)
  static const _watchDelay = Duration(seconds: 45);
  static DateTime? _lastArm;

  static void _armWatch({bool force = false}) {
    if (link.value != BleLink.connected) return; // 시연용 가짜 바이트일 땐 안 함
    final now = DateTime.now();
    // 신호가 1초에 여러 번 와도 10초에 한 번만 다시 예약 (폰에 부담 안 가게)
    if (!force && _lastArm != null && now.difference(_lastArm!) < const Duration(seconds: 10)) {
      return;
    }
    _lastArm = now;
    NotificationService.scheduleWatch(_watchDelay);
  }

  // ── 받기: 히퍼 → 앱 ──
  // 진짜 블루투스뿐 아니라 시연용 버튼도 가짜 바이트를 여기로 넣음
  static void handleData(List<int> data) {
    debugPrint('📥 히퍼 → 앱: ${_hex(data)}');
    if (data.isEmpty) return;
    _armWatch(); // 히퍼 신호가 올 때마다 '앱 꺼짐' 예약 알림을 뒤로 미룸

    // 첫 바이트가 메시지 종류
    switch (data[0]) {
      case 1: // 경고 [1, 물체, 시간×10, 단계]
        if (data.length < 4) return;
        _onAlert(object: data[1], tenths: data[2], level: data[3]);
        break;

      case 2: // 배터리 [2, %]
        if (data.length < 2) return;
        AppSettings.battery.value = data[1].clamp(0, 100).toInt();
        break;

      case 3: // 상태 [3, n] — 0 꺼짐, 1 지키는 중, 2 쉬는 중
        if (data.length < 2) return;
        // 꺼짐(0)은 건드리지 않음: 켜기/끄기는 사용자의 스위치(isOn)가 정함.
        // (연결 직후 히퍼의 처음 상태가 사용자의 스위치를 덮어쓰지 않게)
        if (data[1] == 2) {
          AppSettings.deviceState.value = DeviceState.resting;
        } else if (data[1] == 1) {
          AppSettings.deviceState.value = DeviceState.connected;
        }
        break;

      case 5: // 지켜 준 시간 [5, b0, b1, b2, b3] — 히퍼가 센 누적 초 (b0이 낮은 자리)
        if (data.length < 5) return;
        final sec = data[1] | (data[2] << 8) | (data[3] << 16) | (data[4] << 24);
        UsageService.onBoardSeconds(sec);
        break;

      case 4: // 생존 신호 [4] — 받기만 하고 할 일 없음
        break;

      default:
        debugPrint('알 수 없는 메시지: ${_hex(data)}');
    }
  }

  static void _onAlert({required int object, required int tenths, required int level}) {
    const names = {1: '사람', 2: '기둥', 3: '장애물'};
    final name = names[object] ?? '알 수 없는 물체';
    final isDanger = level >= 1; // 0 주의, 1 위험
    final ttc = tenths / 10; // 25 → 2.5초

    final item = AlertItem(
      title: '$name ${isDanger ? '위험' : '주의'}',
      time: DateTime.now(), // 히퍼는 시간을 안 보내서 폰 시계로 기록
      ttc: ttc,
      isDanger: isDanger,
      lat: LocationService.lat, // 경고가 난 위치 (권한 없으면 null)
      lng: LocationService.lng,
    );

    AlertStore.add(item); // 홈, 리포트에 자동 반영 (진동만 모드여도 기록은 항상 함)

    if (AppSettings.phoneAlert.value) {
      NotificationService.showAlert(
        title: '⚠️ ${item.title}',
        body: '고개를 들어 앞을 확인하세요',
      );
    }
  }

  // [1, 2, 10, 1] → "01 02 0A 01" (확인하기 쉽게 16진수 글자로)
  static String _hex(List<int> data) {
    return data.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');
  }
}