import 'package:flutter/material.dart';
import '../models/alert_item.dart';
import '../models/alert_store.dart';
import '../models/app_settings.dart';
import '../services/notification_service.dart';
import '../services/ble_service.dart';
import 'settings_screen.dart';

class StatusStyle {
  const StatusStyle(this.label, this.bg, this.fg);

  final String label;
  final Color bg;
  final Color fg;
}

StatusStyle statusOf(bool isOn, DeviceState state) {
  if (state == DeviceState.disconnected) {
    return const StatusStyle('연결 안 됨', Color(0xFFEFEFF4), Color(0xFF8E8E93));
  }
  if (state == DeviceState.reconnecting) {
    return const StatusStyle('다시 연결 중', Color(0xFFFCE7DC), Color(0xFF9A3412));
  }
  if (!isOn) {
    return const StatusStyle('꺼짐', Color(0xFFECECEA), Color(0xFF5F5F5A));
  }
  if (state == DeviceState.resting) {
    return const StatusStyle('쉬는 중', Color(0xFFE6F4EA), Color(0xFF1E6B3A));
  }
  return const StatusStyle('지키는 중', Color(0xFFE3EAFB), Color(0xFF163A9E));
}

// 같은 날인지 확인
bool isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const testTitles = ['정면에 사람', '오른쪽 앞 자전거', '정면 기둥'];
  static const testTtcs = [1.2, 2.4, 1.7];   // 테스트용 충돌까지 시간

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      NotificationService.requestPermission();
      BleService.init();
      BleService.autoConnect();
    });
  }

  AlertItem makeAlert() {
    final i = AlertStore.alerts.value.length % testTitles.length;
    final ttc = testTtcs[i];
    return AlertItem(
      title: testTitles[i],
      time: DateTime.now(),
      ttc: ttc,
      isDanger: ttc < 2.0,   // 2초보다 짧으면 위험
    );
  }

  // 가짜 바이트 시험용: 히퍼가 보낸 것처럼 해석 코드에 넣어 봄
  static const fakeMessages = [
    [1, 1, 25, 0], // 사람 주의, 2.5초
    [1, 2, 10, 1], // 기둥 위험, 1.0초
    [1, 3, 20, 0], // 장애물 주의, 2.0초
  ];

  void sendFakeBytes() {
    if (!canAlert()) return;
    final i = AlertStore.alerts.value.length % fakeMessages.length;
    BleService.handleData(fakeMessages[i]);
  }

  bool canAlert() {
    final state = AppSettings.deviceState.value;
    String? reason;

    if (state == DeviceState.disconnected) {
      reason = '히퍼가 연결되어 있지 않아요. 시연하려면 아래에서 "정상"을 눌러 주세요';
    } else if (state == DeviceState.reconnecting) {
      reason = '히퍼와 연결이 끊겨 있어요';
    } else if (!AppSettings.isOn.value) {
      reason = '안전 지킴이가 꺼져 있어서 경고가 오지 않아요';
    } else if (state == DeviceState.resting) {
      reason = '히퍼가 쉬는 중이라 경고가 오지 않아요';
    }

    if (reason == null) return true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(reason)));
    return false;
  }

  void sendAlert() {
    if (!canAlert()) return;
    final item = makeAlert();
    AlertStore.add(item);   // 공용 목록에 추가 → 홈·리포트 둘 다 자동 갱신
    NotificationService.showAlert(
      title: '⚠️ ${item.title}',
      body: '충돌 ${item.ttc.toStringAsFixed(1)}초 전 · 고개를 들어 앞을 확인하세요',
    );
  }

  void sendAlertLater() {
    if (!canAlert()) return;
    final item = makeAlert();
    AlertStore.add(item);
    NotificationService.scheduleAlert(
      title: '⚠️ ${item.title}',
      body: '충돌 ${item.ttc.toStringAsFixed(1)}초 전 · 고개를 들어 앞을 확인하세요',
      delay: const Duration(seconds: 5),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('5초 뒤에 경고가 와요. 홈 화면으로 나가 보세요!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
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
        backgroundColor: const Color(0xFFF2F2F7),
      ),
      // 경고 목록이 바뀔 때마다 다시 그리기
      body: ValueListenableBuilder<List<AlertItem>>(
        valueListenable: AlertStore.alerts,
        builder: (context, alerts, _) {
          final now = DateTime.now();
          final todayCount = alerts.where((a) => isSameDay(a.time, now)).length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 120),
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
                    child: SummaryCard(label: '오늘 받은 경고', value: '$todayCount회'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const MonitorSwitchCard(),
              const SizedBox(height: 12),
              RecentAlertsCard(alerts: alerts.take(5).toList()),   // 최근 5개만
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: sendAlertLater,
                icon: const Icon(Icons.timer_outlined),
                label: const Text('5초 뒤 위험 신호 보내기 (시연용)'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: sendFakeBytes,
                child: const Text('지금 바로 경고 보내기(가짜)'),
              ),
              const SizedBox(height: 16),
              const DemoStateCard(),
            ],
          );
        },
      ),
    );
  }
}

class DeviceCard extends StatelessWidget {
  const DeviceCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppSettings.isOn, AppSettings.deviceState, AppSettings.battery]),
      builder: (context, _) {
        final state = AppSettings.deviceState.value;
        final status = statusOf(AppSettings.isOn.value, state);
        final battery = AppSettings.battery.value;
        final notLinked = state == DeviceState.disconnected || state == DeviceState.reconnecting;

        // 상태에 맞는 연결 문구
        String connText;
        if (state == DeviceState.disconnected) {
          connText = '연결 안 됨 · 기기 탭에서 연결해 주세요';
        } else if (state == DeviceState.reconnecting) {
          connText = '연결 끊김 · 다시 연결 중…';
        } else {
          connText = '연결됨 · 배터리 ${battery == null ? '--' : '$battery%'}';
        }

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
                  child: Opacity(
                    opacity: notLinked ? 0.4 : 1.0,   // 연결 안 되어 있으면 흐리게
                    child: Image.asset('assets/images/puang.png', fit: BoxFit.cover),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Hipper', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(connText, style: const TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
                  const SizedBox(height: 6),
                  StatusBadge(text: status.label, bg: status.bg, fg: status.fg),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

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

class MonitorSwitchCard extends StatelessWidget {
  const MonitorSwitchCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppSettings.isOn, AppSettings.deviceState]),
      builder: (context, _) {
        final isOn = AppSettings.isOn.value;
        final state = AppSettings.deviceState.value;

        String subText;
        if (state == DeviceState.disconnected) {
          subText = '히퍼를 연결하면 앞을 지켜봐요';
        } else if (state == DeviceState.reconnecting) {
          subText = '연결되면 다시 앞을 지켜봐요';
        } else if (!isOn) {
          subText = '카메라가 꺼져 있어요 · 배터리 절약 중';
        } else if (state == DeviceState.resting) {
          subText = '걷지 않거나 주머니 속이라 잠시 쉬고 있어요';
        } else {
          subText = '걸으면서 폰을 보면 앞을 지켜봐요';
        }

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
                    Text(subText, style: const TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
                  ],
                ),
              ),
              Switch.adaptive(
                value: isOn,
                onChanged: (value) {
                  AppSettings.isOn.value = value;
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class DemoStateCard extends StatelessWidget {
  const DemoStateCard({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DeviceState>(
      valueListenable: AppSettings.deviceState,
      builder: (context, state, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('시연용 · 히퍼 상태 바꾸기', style: TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
            const SizedBox(height: 6),
            SegmentedButton<DeviceState>(
              segments: const [
                ButtonSegment(value: DeviceState.disconnected, label: Text('미연결')),
                ButtonSegment(value: DeviceState.connected, label: Text('정상')),
                ButtonSegment(value: DeviceState.resting, label: Text('쉬는 중')),
                ButtonSegment(value: DeviceState.reconnecting, label: Text('끊김')),
              ],
              selected: {state},
              onSelectionChanged: (selection) {
                AppSettings.deviceState.value = selection.first;
              },
            ),
          ],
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
              Text(alert.timeText, style: const TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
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