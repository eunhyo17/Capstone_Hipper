import 'package:flutter/material.dart';
import 'alert_item.dart';

// 앱 전체가 같이 쓰는 경고 기록 (지금은 예시 + 테스트 버튼, 나중엔 블루투스로 들어온 경고)
class AlertStore {
  static final alerts = ValueNotifier<List<AlertItem>>(_samples());

  // 새 경고 추가 (맨 앞에 넣기)
  static void add(AlertItem item) {
    // 새 목록으로 바꿔 끼워야 ValueNotifier가 "바뀌었다"고 알려줌
    alerts.value = [item, ...alerts.value];
  }

  // 예시 데이터: 오늘과 지난 며칠 동안의 경고
  static List<AlertItem> _samples() {
    final now = DateTime.now();

    // n일 전, h시 m분
    DateTime daysAgo(int n, int h, int m) {
      final d = now.subtract(Duration(days: n));
      return DateTime(d.year, d.month, d.day, h, m);
    }

    return [
      AlertItem(title: '정면에 사람', time: now.subtract(const Duration(minutes: 40)), ttc: 1.2, isDanger: true),
      AlertItem(title: '왼쪽 앞 기둥', time: now.subtract(const Duration(minutes: 95)), ttc: 2.4, isDanger: false),
      AlertItem(title: '횡단보도 진입', time: now.subtract(const Duration(minutes: 150)), ttc: 2.8, isDanger: false),
      AlertItem(title: '정면에 자전거', time: daysAgo(1, 18, 20), ttc: 1.0, isDanger: true),
      AlertItem(title: '정면에 사람', time: daysAgo(1, 8, 35), ttc: 1.6, isDanger: true),
      AlertItem(title: '오른쪽 앞 기둥', time: daysAgo(2, 12, 10), ttc: 2.2, isDanger: false),
      AlertItem(title: '정면에 사람', time: daysAgo(3, 9, 5), ttc: 1.4, isDanger: true),
      AlertItem(title: '정면에 사람', time: daysAgo(3, 17, 50), ttc: 1.9, isDanger: true),
    ];
  }
}