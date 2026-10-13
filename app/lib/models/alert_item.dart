// 경고 1건의 정보
class AlertItem {
  const AlertItem({
    required this.title,
    required this.time,
    required this.isDanger,
  });

  final String title;    // 예: '정면에 사람'
  final String time;     // 예: '08:42 · 충돌 1.2초 전'
  final bool isDanger;   // true = 위험, false = 주의
}