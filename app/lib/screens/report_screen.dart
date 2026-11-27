import 'package:flutter/material.dart';
import '../models/alert_item.dart';
import '../models/alert_store.dart';

const weekdayNames = ['월', '화', '수', '목', '금', '토', '일'];

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  bool isWeekly = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: const Text('리포트'),
        backgroundColor: const Color(0xFFF2F2F7),
      ),
      body: ValueListenableBuilder<List<AlertItem>>(
        valueListenable: AlertStore.alerts,
        builder: (context, all, _) {
          // ── 기간 정하기 ──
          final now = DateTime.now();
          final today = DateTime(now.year, now.month, now.day);              // 오늘 0시
          final monday = today.subtract(Duration(days: today.weekday - 1));  // 이번 주 월요일 0시
          final start = isWeekly ? monday : today;

          // 기간 안의 경고만 고르기
          final list = all.where((a) => !a.time.isBefore(start)).toList();

          // ── 계산 ──
          final period = isWeekly ? '이번 주' : '오늘';
          final walkTime = isWeekly ? '2시간 10분' : '23분';   // 아직 가짜 (히퍼 데이터 필요)

          // 평균 경고 시점 = 충돌까지 시간들의 평균
          String avgTiming = '-';
          if (list.isNotEmpty) {
            final sum = list.fold<double>(0, (total, a) => total + a.ttc);
            avgTiming = '${(sum / list.length).toStringAsFixed(1)}초 전';
          }

          // 가장 위험했던 순간 = 충돌까지 시간이 가장 짧은 경고
          AlertItem? worst;
          for (final a in list) {
            if (worst == null || a.ttc < worst.ttc) {
              worst = a;
            }
          }

          // 요일별 횟수 (이번 주 월~일)
          final weekCounts = List<int>.filled(7, 0);   // [0,0,0,0,0,0,0]
          for (final a in all) {
            if (!a.time.isBefore(monday)) {
              weekCounts[a.time.weekday - 1]++;   // weekday: 월=1 ... 일=7
            }
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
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
              HeadlineCard(text: '$period 히퍼가 위험한 순간을\n${list.length}번 알려줬어요'),
              const SizedBox(height: 12),
              StatsCard(walkTime: walkTime, alertCount: '${list.length}회', avgTiming: avgTiming),
              const SizedBox(height: 12),
              WeeklyChartCard(counts: weekCounts, todayIndex: now.weekday - 1),
              const SizedBox(height: 12),
              WorstMomentCard(alert: worst),
            ],
          );
        },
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
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset(
              'assets/images/puang_happy.png',
              width: 64,
              height: 64,
              fit: BoxFit.cover,
            ),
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
  const WeeklyChartCard({super.key, required this.counts, required this.todayIndex});

  final List<int> counts;   // 월~일 횟수 7개
  final int todayIndex;     // 오늘이 몇 번째 칸인지 (월=0)

  @override
  Widget build(BuildContext context) {
    // 가장 큰 값을 기준으로 막대 높이 맞추기 (최대 80)
    final maxCount = counts.fold<int>(0, (m, c) => c > m ? c : m);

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
                for (int i = 0; i < 7; i++)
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
                            // 0회면 얇은 선만, 아니면 비율대로
                            height: maxCount == 0 ? 2 : (counts[i] / maxCount * 80).clamp(2, 80).toDouble(),
                            decoration: BoxDecoration(
                              color: i == todayIndex ? const Color(0xFF1F4FD1) : const Color(0xFFB9C8F2),
                              borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            weekdayNames[i],
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: i == todayIndex ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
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
  const WorstMomentCard({super.key, required this.alert});

  final AlertItem? alert;   // 경고가 하나도 없으면 null

  @override
  Widget build(BuildContext context) {
    final a = alert;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('가장 위험했던 순간', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          if (a == null)
            const Text('아직 경고가 없어요', style: TextStyle(fontSize: 14, color: Color(0xFF5F5F5A)))
          else ...[
            Text(
              '${weekdayNames[a.time.weekday - 1]}요일 ${a.clockText} · ${a.title}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 2),
            Text(
              '충돌 ${a.ttc.toStringAsFixed(1)}초 전에 경고 · 진동 + 배너',
              style: const TextStyle(fontSize: 13, color: Color(0xFF5F5F5A)),
            ),
          ],
        ],
      ),
    );
  }
}