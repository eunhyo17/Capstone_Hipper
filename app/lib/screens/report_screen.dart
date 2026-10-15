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
    final avgTiming = isWeekly ? '1.4초 전' : '1.3초 전';

    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F2),
      appBar: AppBar(
        title: const Text('리포트'),
        backgroundColor: const Color(0xFFF4F4F2),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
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
          StatsCard(walkTime: walkTime, alertCount: '$alertCount회', avgTiming: avgTiming),
          const SizedBox(height: 12),
          const WeeklyChartCard(),
          const SizedBox(height: 12),
          const WorstMomentCard(),
        ],
      ),
    );
  }
}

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
            child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('assets/images/puang_happy.png', fit: BoxFit.cover)),
          ),
          const SizedBox(width: 14),
          Expanded(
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

class StatsCard extends StatelessWidget {
  const StatsCard({
    super.key,
    required this.walkTime,
    required this.alertCount,
    required this.avgTiming,
  });

  final String walkTime;
  final String alertCount;
  final String avgTiming;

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
          Expanded(child: StatItem(label: '평균 경고 시점', value: avgTiming)),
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
                for (int i = 0; i < days.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text('${counts[i]}', style: const TextStyle(fontSize: 11, color: Color(0xFF5F5F5A))),
                          const SizedBox(height: 4),
                          Container(
                            width: double.infinity,
                            height: counts[i] * 20.0,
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
          Text('충돌 1.2초 전에 경고 · 진동 + 배너', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
        ],
      ),
    );
  }
}