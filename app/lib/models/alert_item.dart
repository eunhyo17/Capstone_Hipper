// 경고 1건의 정보
class AlertItem {
  const AlertItem({
    required this.title,
    required this.time,
    required this.ttc,
    required this.isDanger,
  });

  final String title;
  final DateTime time;
  final double ttc;
  final bool isDanger;

  String get clockText {
    final hh = time.hour.toString().padLeft(2, '0');
    final mm = time.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  String get timeText => '$clockText · 충돌 ${ttc.toStringAsFixed(1)}초 전';

  // 저장할 때: 경고 → {이름: 값} 모양으로
  Map<String, dynamic> toJson() {
    return {
      'title': title,
      'time': time.toIso8601String(),   // 날짜를 '2026-10-29T19:40:00' 같은 글자로
      'ttc': ttc,
      'isDanger': isDanger,
    };
  }

  // 불러올 때: {이름: 값} → 경고로
  factory AlertItem.fromJson(Map<String, dynamic> json) {
    return AlertItem(
      title: json['title'] as String,
      time: DateTime.parse(json['time'] as String),
      ttc: (json['ttc'] as num).toDouble(),
      isDanger: json['isDanger'] as bool,
    );
  }
}