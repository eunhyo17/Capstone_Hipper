// 경고 1건의 정보
class AlertItem {
  const AlertItem({
    required this.title,
    required this.time,
    required this.ttc,
    required this.isDanger,
    this.lat,
    this.lng,
  });

  final String title;
  final DateTime time;
  final double ttc;
  final bool isDanger;

  // 경고가 난 위치 (위도/경도). 위치 권한이 없으면 null(빈 값)
  final double? lat;
  final double? lng;

  bool get hasLocation => lat != null && lng != null;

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
      if (lat != null) 'lat': lat,       // 위치가 있을 때만 저장
      if (lng != null) 'lng': lng,
    };
  }

  // 불러올 때: {이름: 값} → 경고로
  // (예전에 저장된 기록은 lat/lng가 없어도 그대로 불러와짐)
  factory AlertItem.fromJson(Map<String, dynamic> json) {
    return AlertItem(
      title: json['title'] as String,
      time: DateTime.parse(json['time'] as String),
      ttc: (json['ttc'] as num).toDouble(),
      isDanger: json['isDanger'] as bool,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
    );
  }
}
