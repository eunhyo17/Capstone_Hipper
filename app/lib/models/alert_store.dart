import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'alert_item.dart';

class AlertStore {
  static final alerts = ValueNotifier<List<AlertItem>>([]);

  static const _key = 'alerts';   // 저장할 때 붙이는 이름표

  // 앱 시작할 때 한 번: 저장된 기록 불러오기
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_key);

    if (saved == null) {
      // 처음 실행이라 저장된 게 없으면 예시 데이터로 시작
      alerts.value = _samples();
      await _save();
      return;
    }

    final list = jsonDecode(saved) as List;   // 글자 → 목록
    final loaded = list.map((e) => AlertItem.fromJson(e as Map<String, dynamic>)).toList();

    // 30일 지난 기록은 버리기 (저장 공간이 계속 늘지 않게)
    final limit = DateTime.now().subtract(const Duration(days: 30));
    alerts.value = loaded.where((a) => a.time.isAfter(limit)).toList();
  }

  // 지금 목록을 폰에 저장
  static Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    final text = jsonEncode(alerts.value.map((a) => a.toJson()).toList());   // 목록 → 글자
    await prefs.setString(_key, text);
  }

  // 새 경고 추가 + 저장
  static void add(AlertItem item) {
    alerts.value = [item, ...alerts.value];
    _save();
  }

  // 기록 전부 지우기 (시연 전에 초기화할 때)
  static Future<void> clear() async {
    alerts.value = [];
    await _save();
  }

  static List<AlertItem> _samples() {
    final now = DateTime.now();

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