import 'package:flutter/material.dart';

class FoundDevice {
  const FoundDevice({
    required this.name,
    required this.battery,
    required this.isStrong,
  });

  final String name;
  final int battery;
  final bool isStrong;
}

class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  bool isSearching = true;
  List<FoundDevice> devices = [];
  String? connectingName;
  String? connectedName;
  String? reconnectingName; // 연결이 끊겨 다시 연결 중인 기기 (지금은 비어 있는 자리)

  static const fakeDevices = [
    FoundDevice(name: 'Hipper-Puang-01', battery: 82, isStrong: true),
    FoundDevice(name: 'Hipper-Puang-02', battery: 40, isStrong: false),
  ];

  @override
  void initState() {
    super.initState();
    startSearch();
  }

  void startSearch() {
    setState(() {
      isSearching = true;
      devices = [];
    });
    Future.delayed(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        isSearching = false;
        devices = fakeDevices;
      });
    });
  }

  void connect(FoundDevice device) {
    setState(() {
      connectingName = device.name;
    });
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (!mounted) return;
      setState(() {
        connectingName = null;
        connectedName = device.name;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${device.name}에 연결됐어요')),
      );
    });
  }

  void disconnect() {
    setState(() {
      connectedName = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('히퍼 연결하기', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text(
                '히퍼 뒤쪽 버튼을 3초간 눌러\n연결 모드로 바꿔 주세요.',
                style: TextStyle(fontSize: 14, color: Color(0xFF5F5F5A), height: 1.5),
              ),
              const SizedBox(height: 20),

              // ③ 안내 그림 (사진)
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
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 6),
                        Text('검색 중…', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),

              Expanded(
                child: ListView(
                  children: [
                    for (final device in devices)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: DeviceTile(
                          device: device,
                          isConnecting: connectingName == device.name,
                          isConnected: connectedName == device.name,
                          isReconnecting: reconnectingName == device.name,
                          onConnect: () => connect(device),
                          onDisconnect: disconnect,
                        ),
                      ),
                  ],
                ),
              ),

              OutlinedButton(
                onPressed: isSearching ? null : startSearch,
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                child: const Text('다시 찾기'),
              ),
              const SizedBox(height: 8),
              const Text(
                '연결하려면 블루투스와 알림 권한이 필요해요.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Color(0xFF5F5F5A)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DeviceTile extends StatelessWidget {
  const DeviceTile({
    super.key,
    required this.device,
    required this.isConnecting,
    required this.isConnected,
    this.isReconnecting = false,
    required this.onConnect,
    required this.onDisconnect,
  });

  final FoundDevice device;
  final bool isConnecting;
  final bool isConnected;
  final bool isReconnecting;
  final VoidCallback onConnect;
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final dim = !device.isStrong;
    final signal = device.isStrong ? '강함' : '약함';
    final subText = isReconnecting
        ? '다시 연결 중…'
        : isConnected
            ? '연결됨 · 배터리 ${device.battery}%'
            : '신호 $signal · 배터리 ${device.battery}%';

    Widget button;
    if (isConnecting || isReconnecting) {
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
    } else if (device.isStrong) {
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
            // ④ 기기 목록 사진 (신호 약하면 흐리게)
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
                  device.name,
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