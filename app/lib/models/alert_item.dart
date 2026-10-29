// 경고 1건의 정보
class AlertItem {
  const AlertItem({
    required this.title,
    required this.time,
    required this.ttc,
    required this.isDanger,
  });

  final String title;     // 예: '정면에 사람'
  final DateTime time;    // 경고가 온 날짜·시각
  final double ttc;       // 충돌까지 남은 시간(초). 예: 1.2
  final bool isDanger;    // true = 위험, false = 주의

  // 화면에 보여줄 '08:42' 형태
  String get clockText {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  // 화면에 보여줄 '08:42 · 충돌 1.2초 전' 형태
  String get timeText => '$clockText · 충돌 ${ttc.toStringAsFixed(1)}초 전';
}