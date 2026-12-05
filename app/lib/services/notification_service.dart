import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

// 알림(배너) 담당
class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  static int _nextId = 0;

  static NotificationDetails _details() {
    return NotificationDetails(
      iOS: DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentSound: true,
      ),
    );
  }

  // 앱 시작할 때 한 번
  static Future<void> init() async {
    tzdata.initializeTimeZones();

    final iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    await _plugin.initialize(InitializationSettings(iOS: iosSettings));
  }

  // 화면이 뜬 뒤에 호출: 알림 권한 요청
  static Future<void> requestPermission() async {
    final granted = await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    print('🔔 알림 권한: $granted');
  }

  // 지금 바로 배너
  static Future<void> showAlert({
    required String title,
    required String body,
  }) async {
    await _plugin.show(_nextId++, title, body, _details());
  }

  // ── 앱 꺼짐 감시용 예약 알림 (번호를 하나로 고정 → 다시 예약하면 이전 것을 덮어씀) ──
  static const _watchId = 900000001;

  static Future<void> scheduleWatch(Duration delay) async {
    try {
      await _plugin.zonedSchedule(
        _watchId,
        '📵 히퍼가 지금 경고를 보낼 수 없어요',
        '히퍼 앱이 꺼져 있어요. 앱을 열면 다시 연결해서 지켜 드려요',
        tz.TZDateTime.now(tz.UTC).add(delay),
        _details(),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    } catch (e) {
      print('예약 알림 실패: $e');
    }
  }

  static Future<void> cancelWatch() async {
    try {
      await _plugin.cancel(_watchId);
    } catch (_) {}
  }

  // iOS에 예약: delay 뒤에 배너
  static Future<void> scheduleAlert({
    required String title,
    required String body,
    required Duration delay,
  }) async {
    await _plugin.zonedSchedule(
      _nextId++,
      title,
      body,
      tz.TZDateTime.now(tz.UTC).add(delay),
      _details(),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}