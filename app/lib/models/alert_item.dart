class AlertItem {
  AlertItem({
    required this.id,
    required this.title,
    required this.time,
    required this.isDanger,
    this.feedback,
  });

  final int id;           // 경고마다 고유 번호 (피드백이 어느 경고 것인지 찾을 때 씀)
  final String title;
  final String time;
  final bool isDanger;
  String? feedback;       // null = 아직 피드백 없음. ? = "비어 있을 수도 있음"
}