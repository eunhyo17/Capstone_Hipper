 import 'package:flutter/material.dart';

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  bool isWeekly = true;   // true = 주간, false = 일간

  @override
  Widget build(BuildContext context) {
    // 예시 데이터 (나중에 실제 기록으로 교체)
    final period = isWeekly ? '이번 주' : '오늘';
    final walkTime = isWeekly ? '2시간 10분' : '23분';
    final alertCount = isWeekly ? 17 : 4;
    final dangerRate = isWeekly ? '76%' : '75%';

    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F2),
      appBar: AppBar(
        title: const Text('리포트'),
        backgroundColor: const Color(0xFFF4F4F2),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // 일간 / 주간 전환 버튼
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('일간')),
              ButtonSegment(value: true, label: Text('주간')),
            ],
            selected: {isWeekly},
            onSelectionChanged: (selection) {
              setState(() {
                isWeekly = selection.first;
              });
            },
          ),
          const SizedBox(height: 12),
          HeadlineCard(text: '$period 히퍼가 위험한 순간을\n$alertCount번 알려줬어요'),
          const SizedBox(height: 12),
          StatsCard(walkTime: walkTime, alertCount: '$alertCount회', dangerRate: dangerRate),
          const SizedBox(height: 12),
          const WeeklyChartCard(),
          const SizedBox(height: 12),
          const WorstMomentCard(),
        ],
      ),
    );
  }
}

// 맨 위 한 줄 요약 카드
class HeadlineCard extends StatelessWidget {
  const HeadlineCard({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFFE3EAFB),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.sentiment_satisfied_alt, color: Color(0xFF1F4FD1), size: 36),
          ),
          const SizedBox(width: 14),
          Expanded(   // 글자가 길면 다음 줄로 넘어가도록 남은 폭을 다 줌
            child: Text(
              text,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

// 숫자 3개 카드
class StatsCard extends StatelessWidget {
  const StatsCard({
    super.key,
    required this.walkTime,
    required this.alertCount,
    required this.dangerRate,
  });

  final String walkTime;
  final String alertCount;
  final String dangerRate;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(child: StatItem(label: '폰 보며 걷기', value: walkTime)),
          Expanded(child: StatItem(label: '받은 경고', value: alertCount)),
          Expanded(child: StatItem(label: "'위험했어요'", value: dangerRate)),
        ],
      ),
    );
  }
}

class StatItem extends StatelessWidget {
  const StatItem({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

// 요일별 막대그래프
class WeeklyChartCard extends StatelessWidget {
  const WeeklyChartCard({super.key});

  static const days = ['월', '화', '수', '목', '금', '토', '일'];
  static const counts = [4, 3, 2, 4, 2, 1, 1];   // 예시 데이터

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('요일별 경고 횟수 (이번 주)', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 16),
          SizedBox(
            height: 140,
            child: Row(
              children: [
                // i = 0부터 6까지, 요일 하나마다 막대 하나
                for (int i = 0; i < days.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,   // 아래에서부터 쌓기
                        children: [
                          Text('${counts[i]}', style: const TextStyle(fontSize: 11, color: Color(0xFF5F5F5A))),
                          const SizedBox(height: 4),
                          Container(
                            width: double.infinity,        // 칸 폭 꽉 채우기
                            height: counts[i] * 20.0,      // 횟수만큼 높이
                            decoration: const BoxDecoration(
                              color: Color(0xFF1F4FD1),
                              borderRadius: BorderRadius.vertical(top: Radius.circular(6)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(days[i], style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// 가장 위험했던 순간
class WorstMomentCard extends StatelessWidget {
  const WorstMomentCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('가장 위험했던 순간', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          SizedBox(height: 6),
          Text('목요일 08:42 · 정면에 사람', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
          SizedBox(height: 2),
          Text("충돌 1.2초 전에 경고 · '위험했어요' 응답", style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
        ],
      ),
    );
  }
}