import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();

  static void Function(String action, String? payload)? onFeedback;

  static int _nextId = 0;

  static NotificationDetails _details() {
    return NotificationDetails(
      iOS: DarwinNotificationDetails(
        categoryIdentifier: 'hipper_alert',
        presentAlert: true,
        presentBanner: true,
        presentSound: true,
      ),
    );
  }

  // 앱 시작할 때: 버튼 2개 등록만 (권한 요청은 화면이 뜬 뒤에 따로)
  static Future<void> init() async {
    tzdata.initializeTimeZones();

    final iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          'hipper_alert',
          actions: [
            DarwinNotificationAction.plain(
              'danger',
              '위험했어요',
              options: {DarwinNotificationActionOption.foreground},
            ),
            DarwinNotificationAction.plain(
              'fine',
              '괜찮았어요',
              options: {DarwinNotificationActionOption.foreground},
            ),
          ],
        ),
      ],
    );

    await _plugin.initialize(
      InitializationSettings(iOS: iosSettings),
      onDidReceiveNotificationResponse: (response) {
        final action = response.actionId;
        if (action != null && action.isNotEmpty) {
          onFeedback?.call(action, response.payload);
        }
      },
    );
  }

  // 화면이 뜬 뒤에 호출: 알림 권한 요청 (허용 창 띄우기)
  static Future<void> requestPermission() async {
    final granted = await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    print('🔔 알림 권한: $granted');
  }

  static Future<void> showAlert({
    required String title,
    required String body,
    required String payload,
  }) async {
    await _plugin.show(_nextId++, title, body, _details(), payload: payload);
  }

  static Future<void> scheduleAlert({
    required String title,
    required String body,
    required String payload,
    required Duration delay,
  }) async {
    await _plugin.zonedSchedule(
      _nextId++,
      title,
      body,
      tz.TZDateTime.now(tz.UTC).add(delay),
      _details(),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }
}