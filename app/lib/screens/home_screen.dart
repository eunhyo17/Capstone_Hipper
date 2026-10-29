import 'package:flutter/material.dart';
import '../models/alert_item.dart';
import '../models/app_settings.dart';
import '../services/notification_service.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<AlertItem> alerts = [
    const AlertItem(title: '정면에 사람', time: '08:42 · 충돌 1.2초 전', isDanger: true),
    const AlertItem(title: '왼쪽 앞 기둥', time: '08:37 · 충돌 2.4초 전', isDanger: false),
    const AlertItem(title: '횡단보도 진입', time: '08:31', isDanger: false),
  ];

  static const testTitles = ['정면에 사람', '오른쪽 앞 자전거', '정면 기둥'];

  @override
  void initState() {
    super.initState();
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

  AlertItem makeAlert() {
    return AlertItem(
      title: testTitles[alerts.length % testTitles.length],
      time: '${nowText()} · 충돌 1.2초 전',
      isDanger: true,
    );
  }

  // 감시가 꺼져 있으면 경고를 막고 안내만 띄움
  bool checkOn() {
    if (AppSettings.isOn.value) return true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('안전 지킴이가 꺼져 있어서 경고가 오지 않아요')),
    );
    return false;
  }

  void sendAlert() {
    if (!checkOn()) return;
    final item = makeAlert();
    setState(() {
      alerts.insert(0, item);
    });
    NotificationService.showAlert(
      title: '⚠️ ${item.title}',
      body: '충돌 1.2초 전 · 고개를 들어 앞을 확인하세요',
    );
  }

  void sendAlertLater() {
    if (!checkOn()) return;
    final item = makeAlert();
    setState(() {
      alerts.insert(0, item);
    });
    NotificationService.scheduleAlert(
      title: '⚠️ ${item.title}',
      body: '충돌 1.2초 전 · 고개를 들어 앞을 확인하세요',
      delay: const Duration(seconds: 5),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('5초 뒤에 경고가 와요. 홈 화면으로 나가 보세요!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F2),
      appBar: AppBar(
        title: const Text('히퍼'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsScreen()),
              );
            },
          ),
        ],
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
          const MonitorSwitchCard(),   // ← 경고 모드 카드 대신 ON/OFF 스위치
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
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Image.asset('assets/images/puang.png', fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 14),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Hipper-Puang-01', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              const Text('연결됨 · 배터리 82%', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
              const SizedBox(height: 6),
              // AppSettings.isOn 값이 바뀔 때마다 이 부분만 다시 그려짐
              ValueListenableBuilder<bool>(
                valueListenable: AppSettings.isOn,
                builder: (context, isOn, _) {
                  return StatusBadge(
                    text: isOn ? '지키는 중' : '꺼짐',
                    bg: isOn ? const Color(0xFFE3EAFB) : const Color(0xFFECECEA),
                    fg: isOn ? const Color(0xFF163A9E) : const Color(0xFF5F5F5A),
                  );
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// 작은 둥근 상태 표시 (감시 중 / 꺼짐 / 나중에 대기·다시 연결 중도 여기에)
class StatusBadge extends StatelessWidget {
  const StatusBadge({super.key, required this.text, required this.bg, required this.fg});

  final String text;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(text, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: fg)),
    );
  }
}

// 감시 ON/OFF 스위치 카드
class MonitorSwitchCard extends StatelessWidget {
  const MonitorSwitchCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.isOn,
      builder: (context, isOn, _) {
        return Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('안전 지킴이', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 2),
                    Text(
                      isOn ? '걸으면서 폰을 보면 앞을 지켜봐요' : '카메라가 꺼져 있어요 · 배터리 절약 중',
                      style: const TextStyle(fontSize: 13, color: Color(0xFF5F5F5A)),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(   // adaptive = 아이폰에서는 아이폰 모양 스위치로
                value: isOn,
                onChanged: (value) {
                  AppSettings.isOn.value = value;   // 값을 바꾸면 보고 있는 곳이 전부 자동 갱신
                },
              ),
            ],
          ),
        );
      },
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
              Text(alert.time, style: const TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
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