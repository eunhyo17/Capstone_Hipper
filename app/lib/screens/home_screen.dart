import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/alert_item.dart';
import '../models/alert_store.dart';
import '../models/app_settings.dart';
import '../services/notification_service.dart';
import '../services/ble_service.dart';
import '../services/usage_service.dart';
import '../services/location_service.dart';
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
  // 시연 도구는 평소엔 숨김. 위쪽 '히퍼' 제목을 2초 안에 5번 누르면 보이고/숨겨져요.
  bool showDemo = false;
  int _titleTaps = 0;
  DateTime? _lastTitleTap;

  void _onTitleTap() {
    final now = DateTime.now();
    if (_lastTitleTap == null || now.difference(_lastTitleTap!) > const Duration(seconds: 2)) {
      _titleTaps = 0;
    }
    _lastTitleTap = now;
    _titleTaps++;
    if (_titleTaps >= 5) {
      _titleTaps = 0;
      setState(() => showDemo = !showDemo);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(showDemo ? '시연 도구를 켰어요' : '시연 도구를 숨겼어요')),
      );
    }
  }

  static const testTitles = ['정면에 사람', '오른쪽 앞 자전거', '정면 기둥'];
  static const testTtcs = [1.2, 2.4, 1.7];   // 테스트용 충돌까지 시간

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await NotificationService.requestPermission(); // 알림 허용 팝업이 끝난 뒤에
      BleService.init();
      UsageService.init(); // 히퍼가 보내 준 지켜 준 시간 불러오기
      BleService.autoConnect();
      LocationService.init(); // 위치 허용 팝업 + 위험 장소 지켜보기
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
      lat: LocationService.lat,   // 시연 경고도 위치를 같이 기록
      lng: LocationService.lng,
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
      body: '고개를 들어 앞을 확인하세요',
    );
  }

  void sendAlertLater() {
    if (!canAlert()) return;
    final item = makeAlert();
    AlertStore.add(item);
    NotificationService.scheduleAlert(
      title: '⚠️ ${item.title}',
      body: '고개를 들어 앞을 확인하세요',
      delay: const Duration(seconds: 5),
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('5초 뒤에 경고가 와요. 홈 화면으로 나가 보세요!')),
    );
  }

  // 시연/PPT용: 지켜 준 시간을 직접 정하기
  Future<void> _setUsage() async {
    final todayCtrl = TextEditingController();
    final weekCtrl = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('지켜 준 시간 직접 넣기'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: todayCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '오늘 (분)', hintText: '예: 47'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: weekCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '이번 주 전체 (분)', hintText: '예: 130'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'reset'), child: const Text('0으로 초기화')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'ok'), child: const Text('넣기')),
        ],
      ),
    );
    final t = int.tryParse(todayCtrl.text.trim());
    final w = int.tryParse(weekCtrl.text.trim());
    todayCtrl.dispose();
    weekCtrl.dispose();
    if (action == 'reset') {
      await UsageService.reset();
    } else if (action == 'ok' && t != null) {
      await UsageService.setSample(todayMin: t, weekMin: w ?? t);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: AppBar(
        title: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _onTitleTap,
          child: const Text('히퍼'),
        ),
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
                  Expanded(
                    child: ListenableBuilder(
                      listenable: UsageService.tick,
                      builder: (context, _) => SummaryCard(
                        label: '오늘 히퍼가 지켜 준 시간',
                        value: UsageService.formatClock(UsageService.todayMs()),
                      ),
                    ),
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
              if (showDemo) ...[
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
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: _setUsage,
                  child: const Text('지켜 준 시간 직접 넣기 (시연용)'),
                ),
                const SizedBox(height: 16),
                const LocationDemoCard(),
              ],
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
      listenable: Listenable.merge([AppSettings.isOn, AppSettings.deviceState]),
      builder: (context, _) {
        final state = AppSettings.deviceState.value;
        final status = statusOf(AppSettings.isOn.value, state);
        final notLinked = state == DeviceState.disconnected || state == DeviceState.reconnecting;

        // 상태에 맞는 연결 문구
        String connText;
        if (state == DeviceState.disconnected) {
          connText = '연결 안 됨 · 기기 탭에서 연결해 주세요';
        } else if (state == DeviceState.reconnecting) {
          connText = '연결 끊김 · 다시 연결 중…';
        } else if (!AppSettings.isOn.value) {
          connText = '연결됨 · 히퍼가 꺼져 있어요';
        } else if (state == DeviceState.resting) {
          connText = '연결됨 · 히퍼가 쉬는 중';
        } else {
          connText = '연결됨 · 히퍼가 지켜보는 중';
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
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Image.asset('assets/images/puang_love.png', fit: BoxFit.contain),
                    ),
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
          subText = '카메라가 꺼져 있어요 · 절전 중';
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

// 시연용 · 위험 장소(위치) 카드
class LocationDemoCard extends StatefulWidget {
  const LocationDemoCard({super.key});

  @override
  State<LocationDemoCard> createState() => _LocationDemoCardState();
}

class _LocationDemoCardState extends State<LocationDemoCard> {
  bool busy = false; // 위치 받는 중이면 true → 버튼 잠금 (두 번 눌림 방지)

  Future<void> register() async {
    if (busy) return;
    setState(() => busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await LocationService.addDemoSpotHere();
    if (!mounted) return;
    setState(() => busy = false);
    messenger.showSnackBar(SnackBar(
      content: Text(ok
          ? '지금 위치를 위험 장소로 등록했어요. 50m 넘게 멀어졌다가 다시 오면 선경고가 와요'
          : '위치를 아직 못 받았어요. 잠시 뒤 다시 눌러 주세요'),
    ));
  }

  // 시연 전에 깨끗하게: 경고 기록 + 위험 장소 + 지켜 준 시간 전부 지우기
  Future<void> resetAll() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('전부 지울까요?'),
        content: const Text('경고 기록, 위험 장소, 지켜 준 시간이 모두 지워져요. 리포트도 비워져요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('지우기')),
        ],
      ),
    );
    if (yes != true) return;
    await LocationService.resetAll();
    await UsageService.reset();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('경고 기록, 위험 장소, 지켜 준 시간을 모두 지웠어요')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        LocationService.status,
        LocationService.hotspots,
        LocationService.nearest,
      ]),
      builder: (context, _) {
        final status = LocationService.status.value;
        final spots = LocationService.hotspots.value;
        final dist = LocationService.nearest.value;
        final demoCount = spots.where((h) => h.isDemo).length;
        final alertCount = spots.length - demoCount;

        String info;
        switch (status) {
          case LocStatus.unknown:
            info = '위치 확인 중…';
            break;
          case LocStatus.off:
            info = '폰의 위치 서비스가 꺼져 있어요 (설정 → 개인정보 보호 → 위치 서비스)';
            break;
          case LocStatus.denied:
            info = '위치 권한이 없어요. 설정에서 위치를 "앱을 사용하는 동안"으로 바꿔 주세요';
            break;
          case LocStatus.ok:
            if (spots.isEmpty) {
              info = '아직 위험 장소가 없어요 (같은 곳에서 경고 3번 → 위험 장소)';
            } else {
              final d = dist == null ? '--' : '${dist.round()}m';
              info = '위험 장소 ${spots.length}곳 (경고 기록 $alertCount · 직접 등록 $demoCount)\n'
                  '가장 가까운 곳까지 $d';
            }
            break;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('시연용 · 위험 장소 (위치)', style: TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(info, style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 10),
                  if (status == LocStatus.denied || status == LocStatus.off)
                    FilledButton(
                      onPressed: () => launchUrl(Uri.parse('app-settings:')),
                      child: const Text('설정 열기'),
                    )
                  else ...[
                    FilledButton.tonal(
                      onPressed: status == LocStatus.ok && !busy ? register : null,
                      child: Text(busy ? '위치 확인 중…' : '지금 위치를 위험 장소로 등록'),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: LocationService.testPreWarn,
                            child: const Text('선경고 미리보기'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextButton(
                            onPressed: LocationService.clearDemoSpots,
                            child: const Text('등록한 곳 지우기'),
                          ),
                        ),
                      ],
                    ),
                    TextButton(
                      onPressed: resetAll,
                      style: TextButton.styleFrom(foregroundColor: const Color(0xFF9A3412)),
                      child: const Text('경고·위험 장소·지켜 준 시간 전부 지우기 (시연 전 초기화)'),
                    ),
                  ],
                ],
              ),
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