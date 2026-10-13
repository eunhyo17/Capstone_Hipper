import 'package:flutter/material.dart';
import '../models/alert_item.dart';
import '../services/notification_service.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<AlertItem> alerts = [
    AlertItem(id: 1, title: '정면에 사람', time: '08:42 · 충돌 1.2초 전', isDanger: true),
    AlertItem(id: 2, title: '왼쪽 앞 기둥', time: '08:37 · 충돌 2.4초 전', isDanger: false),
    AlertItem(id: 3, title: '횡단보도 진입', time: '08:31', isDanger: false),
  ];

  // 경고 기준: 충돌 몇 초 전에 경고할지 (피드백에 따라 바뀜)
  double threshold = 2.0;

  static const testTitles = ['정면에 사람', '오른쪽 앞 자전거', '정면 기둥'];

  @override
  void initState() {
    super.initState();
    NotificationService.onFeedback = handleFeedback;
    WidgetsBinding.instance.addPostFrameCallback((_) { 
      NotificationService.requestPermission(); 
    });     
  }

  String nowText() {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  // 경고 1건 만들기
  AlertItem makeAlert() {
    return AlertItem(
      id: DateTime.now().millisecondsSinceEpoch,
      title: testTitles[alerts.length % testTitles.length],
      time: '${nowText()} · 충돌 1.2초 전',
      isDanger: true,
    );
  }

  // 지금 바로: 목록 추가 + 배너
  void sendAlert() {
    final item = makeAlert();
    setState(() {
      alerts.insert(0, item);
    });
    NotificationService.showAlert(
      title: '⚠️ ${item.title}',
      body: '충돌 1.2초 전 · 고개를 들어 앞을 확인하세요',
      payload: '${item.id}',
    );
  }

  // 시연용: iOS에 5초 뒤 배너 예약
  void sendAlertLater() {
    final item = makeAlert();
    setState(() {
      alerts.insert(0, item);
    });
    NotificationService.scheduleAlert(
      title: '⚠️ ${item.title}',
      body: '충돌 1.2초 전 · 고개를 들어 앞을 확인하세요',
      payload: '${item.id}',
      delay: const Duration(seconds: 5),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('5초 뒤에 경고가 와요. 홈 화면으로 나가 보세요!')),
    );
  }

  // 배너의 '위험했어요 / 괜찮았어요' 버튼을 누르면 실행
  void handleFeedback(String action, String? payload) {
    final id = int.tryParse(payload ?? '');

    setState(() {
      for (final alert in alerts) {
        if (alert.id == id) {
          alert.feedback = action == 'danger' ? '위험했어요' : '괜찮았어요';
        }
      }

      if (action == 'danger') {
        threshold = threshold + 0.1;
      } else {
        threshold = threshold - 0.1;
      }
      threshold = threshold.clamp(1.0, 3.0).toDouble();
    });

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('피드백 반영! 이제 충돌 ${threshold.toStringAsFixed(1)}초 전에 경고해요')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F2),
      appBar: AppBar(
        title: const Text('히퍼'),
        backgroundColor: const Color(0xFFF4F4F2),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const DeviceCard(),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: SummaryCard(label: '오늘 폰 보며 걸은 시간', value: '23분'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SummaryCard(label: '오늘 받은 경고', value: '${alerts.length}회'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ModeCard(threshold: threshold),
          const SizedBox(height: 12),
          RecentAlertsCard(alerts: alerts),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: sendAlertLater,
            icon: const Icon(Icons.timer_outlined),
            label: const Text('5초 뒤 위험 신호 보내기 (시연용)'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: sendAlert,
            child: const Text('지금 바로 경고 보내기'),
          ),
        ],
      ),
    );
  }
}

class DeviceCard extends StatelessWidget {
  const DeviceCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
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
            child: const Icon(Icons.smart_toy_outlined, color: Color(0xFF1F4FD1), size: 32),
          ),
          const SizedBox(width: 14),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hipper-Puang-01', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              SizedBox(height: 4),
              Text('연결됨 · 배터리 82%', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
            ],
          ),
        ],
      ),
    );
  }
}

class SummaryCard extends StatelessWidget {
  const SummaryCard({super.key, required this.label, required this.value});

  final String label;
  final String value;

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
          Text(label, style: const TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

class ModeCard extends StatelessWidget {
  const ModeCard({super.key, required this.threshold});

  final double threshold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('경고 모드', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
              const SizedBox(height: 2),
              Text(
                '인도 · 충돌 ${threshold.toStringAsFixed(1)}초 전 경고',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          OutlinedButton(
            onPressed: () {},
            child: const Text('변경'),
          ),
        ],
      ),
    );
  }
}

class RecentAlertsCard extends StatelessWidget {
  const RecentAlertsCard({super.key, required this.alerts});

  final List<AlertItem> alerts;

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
          const Text('최근 경고', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          for (final alert in alerts) AlertRow(alert: alert),
        ],
      ),
    );
  }
}

class AlertRow extends StatelessWidget {
  const AlertRow({super.key, required this.alert});

  final AlertItem alert;

  @override
  Widget build(BuildContext context) {
    final subText = alert.feedback == null ? alert.time : '${alert.time} · ${alert.feedback}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(alert.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(subText, style: const TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
            ],
          ),
          LevelBadge(isDanger: alert.isDanger),
        ],
      ),
    );
  }
}

class LevelBadge extends StatelessWidget {
  const LevelBadge({super.key, required this.isDanger});

  final bool isDanger;

  @override
  Widget build(BuildContext context) {
    final bg = isDanger ? const Color(0xFFFCE7DC) : const Color(0xFFECECEA);
    final fg = isDanger ? const Color(0xFF9A3412) : const Color(0xFF44443F);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        isDanger ? '위험' : '주의',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg),
      ),
    );
  }
}