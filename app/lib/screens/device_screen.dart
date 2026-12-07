import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/app_settings.dart';
import '../services/ble_service.dart';

// 히퍼 연결하기 (기기 탭) — 진짜 블루투스 검색·연결
class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  List<ScanResult> results = [];   // 검색으로 찾은 히퍼들
  bool isSearching = false;
  bool searched = false;           // '히퍼 찾기'를 한 번이라도 눌렀는지
  BluetoothAdapterState adapter = BluetoothAdapterState.unknown;   // 폰 블루투스 켜짐/꺼짐
  String? connectingId;            // 지금 연결을 시도 중인 기기 ID
  String? connectedName;           // 연결된 기기 이름 (자동 연결이면 모름 → 'Hipper')

  StreamSubscription? _scanSub;
  StreamSubscription? _scanningSub;
  StreamSubscription? _adapterSub;

  @override
  void initState() {
    super.initState();
    // 검색 결과가 올 때마다 목록 갱신
    _scanSub = BleService.scanResults.listen((r) {
      if (mounted) setState(() => results = r);
    });
    // 검색 중인지 지켜보기
    _scanningSub = BleService.isScanning.listen((s) {
      if (mounted) setState(() => isSearching = s);
    });
    // 폰 블루투스 켜짐/꺼짐 지켜보기
    _adapterSub = FlutterBluePlus.adapterState.listen((s) {
      if (mounted) setState(() => adapter = s);
    });
    // 앱이 켜질 때 자동 연결(autoConnect)도 검색을 쓰므로, 여기서는 자동으로 검색하지 않고
    // 사용자가 '히퍼 찾기'를 누를 때만 검색해요.
  }

  @override
  void dispose() {
    _scanSub?.cancel();
    _scanningSub?.cancel();
    _adapterSub?.cancel();
    super.dispose();
  }

  void snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  // 아이폰 설정 앱의 'Hipper' 화면 열기 (블루투스 권한을 다시 켤 수 있는 곳)
  Future<void> openSettings() async {
    try {
      final ok = await launchUrl(Uri.parse('app-settings:'));
      if (!ok) snack('설정을 열지 못했어요. 아이폰 설정에서 Hipper를 찾아 주세요');
    } catch (_) {
      snack('설정을 열지 못했어요. 아이폰 설정에서 Hipper를 찾아 주세요');
    }
  }

  // 기기 이름 꺼내기 (없으면 'Hipper')
  String nameOf(ScanResult r) {
    if (r.device.platformName.isNotEmpty) return r.device.platformName;
    if (r.advertisementData.advName.isNotEmpty) return r.advertisementData.advName;
    return 'Hipper';
  }

  Future<void> startSearch() async {
    if (adapter == BluetoothAdapterState.unauthorized) {
      // 안내 + 오른쪽에 '설정 열기' 버튼이 달린 알림
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: const Text('블루투스 권한이 꺼져 있어요'),
        action: SnackBarAction(label: '설정 열기', onPressed: openSettings),
      ));
      return;
    }
    if (adapter != BluetoothAdapterState.on) {
      snack('블루투스가 꺼져 있어요. 설정에서 켜 주세요');
      return;
    }
    setState(() {
      results = [];
      searched = true;
    });
    try {
      await BleService.startScan();   // 서비스 UUID로 걸러서 히퍼만 찾음
    } catch (e) {
      snack('검색을 시작하지 못했어요');
      debugPrint('검색 실패: $e');
    }
  }

  Future<void> connect(ScanResult r) async {
    setState(() => connectingId = r.device.remoteId.str);
    try {
      await BleService.connect(r.device);
      connectedName = nameOf(r);
      snack('${nameOf(r)}에 연결됐어요');
    } catch (e) {
      snack('연결하지 못했어요. 히퍼가 켜져 있고 가까이 있는지 확인해 주세요');
      debugPrint('연결 실패: $e');
    } finally {
      if (mounted) setState(() => connectingId = null);
    }
  }

  Future<void> disconnect() async {
    await BleService.forgetLast();   // 직접 끊으면 다음에 앱을 켤 때 자동 연결하지 않음
    await BleService.disconnect();
    connectedName = null;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      // 다른 탭들처럼 위쪽 바에 가운데 제목
      appBar: AppBar(
        title: const Text('히퍼 연결하기'),
        backgroundColor: const Color(0xFFF2F2F7),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 제목과 너무 떨어져 보여서 살짝 위로 (아래 칸들은 간격을 줄여서 같이 올라옴)
              Transform.translate(
                offset: const Offset(0, -4),
                child: const Text(
                  '폰 가까이에서 아래 "히퍼 찾기"를 누르면\n근처의 히퍼를 찾아 연결해요.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: Color(0xFF5F5F5A), height: 1.5),
                ),
              ),
              const SizedBox(height: 12),

              // 안내 그림
              Container(
                height: MediaQuery.of(context).size.height * 0.4,
                decoration: BoxDecoration(
                  color: const Color(0xFFF2F2F7),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.asset('assets/images/connect_guide.png', fit: BoxFit.cover, alignment: Alignment.topCenter),
                ),
              ),
              const SizedBox(height: 24),

              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('근처의 히퍼', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  if (isSearching)
                    const Row(
                      children: [
                        SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 6),
                        Text('검색 중…', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // 연결 상태나 배터리가 바뀌면 목록 다시 그리기
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([BleService.link, AppSettings.battery, AppSettings.deviceState]),
                  builder: (context, _) => ListView(children: buildList()),
                ),
              ),

              OutlinedButton(
                onPressed: isSearching ? null : startSearch,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                child: Text(results.isEmpty ? '히퍼 찾기' : '다시 찾기'),
              ),
              const SizedBox(height: 8),
              const Text(
                '연결하려면 블루투스와 알림 권한이 필요해요.\n위치 권한을 허용하면 자주 경고가 난 곳도 알려 드려요.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Color(0xFF5F5F5A)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 목록에 들어갈 줄들
  List<Widget> buildList() {
    final link = BleService.link.value;
    final reconnecting = AppSettings.deviceState.value == DeviceState.reconnecting;
    final connectedId = BleService.connectedId;
    final battery = AppSettings.battery.value;
    final batteryText = battery == null ? '--' : '$battery%';
    final items = <Widget>[];

    // 1) 블루투스 권한이 없거나 꺼져 있을 때
    if (adapter == BluetoothAdapterState.unauthorized) {
      items.add(Column(
        children: [
          const InfoText('블루투스 권한이 꺼져 있어요.\n설정에서 Hipper의 블루투스를 켜 주세요.'),
          FilledButton(onPressed: openSettings, child: const Text('설정 열기')),
        ],
      ));
      return items;
    }
    if (adapter == BluetoothAdapterState.off) {
      items.add(const InfoText('폰의 블루투스가 꺼져 있어요. 제어센터나 설정에서 켜 주세요.'));
      return items;
    }

    // 2) 연결된 히퍼 (연결되면 광고를 멈춰서 검색 결과에 안 나오므로 따로 보여줌)
    if (link == BleLink.connected && connectedId != null) {
      items.add(DeviceTile(
        name: connectedName ?? 'Hipper',
        subText: '연결됨 · 배터리 $batteryText',
        isStrong: true,
        isConnecting: false,
        isConnected: true,
        onConnect: () {},
        onDisconnect: disconnect,
      ));
    }

    // 3) 갑자기 끊겨서 다시 연결하는 중일 때: 그만두고 싶으면 '연결 해제'
    if (reconnecting) {
      items.add(DeviceTile(
        name: connectedName ?? 'Hipper',
        subText: '연결 끊김 · 다시 연결하는 중…',
        isStrong: true,
        isConnecting: false,
        isConnected: true,   // '연결 해제' 버튼을 보여주려고
        onConnect: () {},
        onDisconnect: disconnect,   // 누르면 다시 연결 시도를 멈춤
      ));
    } else if (link == BleLink.connecting && connectingId == null) {
      // 앱이 켜질 때 기억해 둔 히퍼에 자동 연결 중
      items.add(const InfoText('기억해 둔 히퍼에 연결하는 중…'));
    }

    // 4) 검색 결과 (신호 센 순서, 연결된 기기는 빼고)
    final sorted = [...results]..sort((a, b) => b.rssi.compareTo(a.rssi));
    for (final r in sorted) {
      final id = r.device.remoteId.str;
      if (id == connectedId) continue;
      final strong = r.rssi >= -70;   // -70dBm보다 크면(0에 가까우면) 가까이 있음
      items.add(DeviceTile(
        name: nameOf(r),
        subText: '신호 ${strong ? '강함' : '약함'} (${r.rssi} dBm)',
        isStrong: strong,
        isConnecting: connectingId == id,
        isConnected: false,
        // 이미 다른 히퍼와 연결 중이면 연결 버튼 막기
        onConnect: link == BleLink.disconnected && !reconnecting ? () => connect(r) : null,
        onDisconnect: () {},
      ));
    }

    // 5) 아무것도 없을 때 안내
    if (items.isEmpty && !isSearching) {
      items.add(InfoText(searched
          ? '근처에서 히퍼를 찾지 못했어요.\n히퍼가 켜져 있는지 확인하고 다시 찾아 주세요.'
          : '아직 찾은 히퍼가 없어요.'));
    }

    return [
      for (final w in items) Padding(padding: const EdgeInsets.only(bottom: 10), child: w),
    ];
  }
}

// 안내 문구
class InfoText extends StatelessWidget {
  const InfoText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 13, color: Color(0xFF5F5F5A), height: 1.5),
      ),
    );
  }
}

// 기기 한 줄
class DeviceTile extends StatelessWidget {
  const DeviceTile({
    super.key,
    required this.name,
    required this.subText,
    required this.isStrong,
    required this.isConnecting,
    required this.isConnected,
    required this.onConnect,
    required this.onDisconnect,
  });

  final String name;
  final String subText;
  final bool isStrong;
  final bool isConnecting;
  final bool isConnected;
  final VoidCallback? onConnect;   // null이면 버튼이 비활성(회색)
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final dim = !isStrong && !isConnected;

    Widget button;
    if (isConnecting) {
      button = const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2));
    } else if (isConnected) {
      // 연결 해제는 눈에 덜 띄게 작은 글자 버튼으로
      button = TextButton(
        onPressed: onDisconnect,
        style: TextButton.styleFrom(
          foregroundColor: const Color(0xFF8F8F8A),
          minimumSize: Size.zero,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 12),
        ),
        child: const Text('연결 해제'),
      );
    } else if (isStrong) {
      button = FilledButton(onPressed: onConnect, child: const Text('연결'));
    } else {
      button = OutlinedButton(onPressed: onConnect, child: const Text('연결'));
    }

    Color bgColor = Colors.white;
    if (isConnected) {
      bgColor = const Color(0xFFE3EAFB);
    } else if (dim) {
      bgColor = const Color(0xFFF7F7F5);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border.all(color: const Color(0xFFE4E4E0)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFF2F2F7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Opacity(
                opacity: dim ? 0.4 : 1.0,
                child: Image.asset('assets/images/puang.png', fit: BoxFit.cover),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: dim ? const Color(0xFF8F8F8A) : const Color(0xFF1B1B1A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(subText, style: const TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
              ],
            ),
          ),
          button,
        ],
      ),
    );
  }
}