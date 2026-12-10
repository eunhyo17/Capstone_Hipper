import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// "히퍼가 지켜 준 시간" — 앱이 직접 초를 세지 않고, 히퍼(보드)가 보내 주는
// 누적 초 `[5, b0, b1, b2, b3]` (b0이 가장 낮은 자리, 4바이트)로만 갱신해요.
// 예) 05 0E 00 00 00 → 14초 → 화면에 00:14
// 날짜별 합계(오늘/이번 주)는 "이번에 받은 값 − 지난번에 받은 값"으로 쌓아요.
class UsageService {
  static const _daysKey = 'usage_ms_by_day';
  static const _lastKey = 'usage_last_board_sec';

  // 새 값을 받으면 바뀌어서 화면이 다시 그려져요
  static final tick = ValueNotifier<int>(0);

  static final Map<String, int> _days = {};   // '2026-12-09' → 밀리초
  static int? _lastBoardSec;                  // 지난번에 받은 히퍼의 누적 초
  static SharedPreferences? _prefs;
  static bool _started = false;

  static String _key(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static Future<void> init() async {
    if (_started) return;
    _started = true;
    _prefs = await SharedPreferences.getInstance();
    try {
      final raw = _prefs!.getString(_daysKey);
      if (raw != null) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        for (final e in map.entries) {
          _days[e.key] = (e.value as num).toInt();
        }
      }
      _lastBoardSec = _prefs!.getInt(_lastKey);
    } catch (_) {
      // 저장된 값이 깨졌으면 새로 시작
    }
    tick.value++;
  }

  // 히퍼가 보낸 누적 초를 받았을 때 (BLE 0x05)
  static void onBoardSeconds(int sec) {
    final last = _lastBoardSec;
    // 처음 받거나 히퍼가 다시 켜져서 숫자가 작아졌으면 받은 값 그대로, 아니면 늘어난 만큼만
    final delta = (last == null || sec < last) ? sec : sec - last;
    _lastBoardSec = sec;
    if (delta > 0) {
      final k = _key(DateTime.now());
      _days[k] = (_days[k] ?? 0) + delta * 1000;
    }
    _save();
    tick.value++;
  }

  static void _save() {
    // 오래된 기록(40일 전)은 지우기
    final limit = DateTime.now().subtract(const Duration(days: 40));
    _days.removeWhere((k, _) => k.compareTo(_key(limit)) < 0);
    _prefs?.setString(_daysKey, jsonEncode(_days));
    if (_lastBoardSec != null) _prefs?.setInt(_lastKey, _lastBoardSec!);
  }

  static int todayMs() => _days[_key(DateTime.now())] ?? 0;

  // 이번 주 월요일부터 오늘까지
  static int weekMs() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    var sum = 0;
    for (var i = 0; i < today.weekday; i++) {
      sum += _days[_key(today.subtract(Duration(days: i)))] ?? 0;
    }
    return sum;
  }

  // 시연/PPT용: 오늘 값과 이번 주 합계를 직접 정하기 (분 단위)
  // 이번 주 합계에서 오늘을 뺀 나머지는 오늘 이전 날들에 똑같이 나눠 담아요.
  static Future<void> setSample({required int todayMin, required int weekMin}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    _days[_key(today)] = todayMin * 60000;
    final before = today.weekday - 1;   // 이번 주에서 오늘 이전 날 수 (월요일이면 0)
    if (before > 0) {
      final rest = weekMin > todayMin ? weekMin - todayMin : 0;
      final per = rest * 60000 ~/ before;
      for (var i = 1; i <= before; i++) {
        _days[_key(today.subtract(Duration(days: i)))] = per;
      }
    }
    _save();
    tick.value++;
  }

  // 시연 전에 값 비우기용 (히퍼의 누적 초 기준점은 그대로 두어서, 이후 늘어난 만큼만 쌓여요)
  static Future<void> reset() async {
    _days.clear();
    _save();
    tick.value++;
  }

  // 00:14 (1시간 넘으면 1:05:30) 형태
  static String formatClock(int ms) {
    final total = ms ~/ 1000;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    if (h > 0) return '$h:${two(m)}:${two(s)}';
    return '${two(m)}:${two(s)}';
  }
}
