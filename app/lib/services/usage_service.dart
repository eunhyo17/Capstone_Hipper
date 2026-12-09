import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/app_settings.dart';
import 'ble_service.dart';

// "히퍼가 지켜 준 시간" = 히퍼가 연결되어 있고 안전 지킴이가 켜져 있던 시간의 합계.
// 날짜별로 쌓아서 폰 안에 저장해요. (오늘 / 이번 주)
class UsageService {
  static const _prefsKey = 'usage_ms_by_day';

  // 화면이 다시 그려지도록 15초마다 바뀌는 숫자
  static final tick = ValueNotifier<int>(0);

  static final Map<String, int> _days = {};   // '2026-12-09' → 밀리초
  static DateTime? _since;                    // 지금 세고 있다면 언제부터인지
  static Timer? _timer;
  static SharedPreferences? _prefs;
  static bool _started = false;

  static bool get _counting =>
      BleService.link.value == BleLink.connected && AppSettings.isOn.value;

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static Future<void> init() async {
    if (_started) return;
    _started = true;
    _prefs = await SharedPreferences.getInstance();
    try {
      final raw = _prefs!.getString(_prefsKey);
      if (raw != null) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        for (final e in map.entries) {
          _days[e.key] = (e.value as num).toInt();
        }
      }
    } catch (_) {
      // 저장된 값이 깨졌으면 새로 시작
    }
    BleService.link.addListener(_sync);
    AppSettings.isOn.addListener(_sync);
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      _sync();
      tick.value++;
    });
    _sync();
    tick.value++;
  }

  // 세는 조건이 바뀌었는지 보고, 쌓을 것을 쌓기
  static void _sync() {
    final now = DateTime.now();
    _accumulate(now);
    _since = _counting ? now : null;
    _save();
    tick.value++;
  }

  // _since부터 now까지를 날짜별로 나눠서 합계에 더하기 (자정을 넘겨도 OK)
  static void _accumulate(DateTime now) {
    var from = _since;
    if (from == null) return;
    while (from!.isBefore(now)) {
      final endOfDay = DateTime(from.year, from.month, from.day + 1);
      final to = endOfDay.isBefore(now) ? endOfDay : now;
      final k = _key(from);
      _days[k] = (_days[k] ?? 0) + to.difference(from).inMilliseconds;
      from = to;
    }
  }

  static void _save() {
    // 오래된 기록(40일 전)은 지우기
    final limit = DateTime.now().subtract(const Duration(days: 40));
    _days.removeWhere((k, _) => k.compareTo(_key(limit)) < 0);
    _prefs?.setString(_prefsKey, jsonEncode(_days));
  }

  // 지금 세는 중인 부분까지 포함해서 하루치 계산
  static int _dayMs(DateTime day) {
    var ms = _days[_key(day)] ?? 0;
    final s = _since;
    if (s != null) {
      final now = DateTime.now();
      final start = DateTime(day.year, day.month, day.day);
      final end = DateTime(day.year, day.month, day.day + 1);
      final from = s.isAfter(start) ? s : start;
      final to = now.isBefore(end) ? now : end;
      if (to.isAfter(from)) ms += to.difference(from).inMilliseconds;
    }
    return ms;
  }

  static int todayMs() => _dayMs(DateTime.now());

  // 이번 주 월요일부터 오늘까지
  static int weekMs() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var sum = 0;
    for (var i = 0; i < today.weekday; i++) {
      sum += _dayMs(today.subtract(Duration(days: i)));
    }
    return sum;
  }

  // 시연 전에 값 비우기용
  static Future<void> reset() async {
    _days.clear();
    _since = _counting ? DateTime.now() : null;
    _save();
    tick.value++;
  }

  static String format(int ms) {
    final minutes = ms ~/ 60000;
    if (minutes < 1) return ms > 0 ? '1분 미만' : '0분';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '$m분';
    return m == 0 ? '$h시간' : '$h시간 $m분';
  }
}
