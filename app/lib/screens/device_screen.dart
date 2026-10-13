import 'package:flutter/material.dart';

// 검색된 히퍼 1대의 정보 (지금은 가짜 데이터, 나중에 블루투스 검색 결과로 교체)
class FoundDevice {
  const FoundDevice({
    required this.name,
    required this.battery,
    required this.isStrong,
  });

  final String name;
  final int battery;      // 배터리 %
  final bool isStrong;    // 신호 강함 / 약함
}

class DeviceScreen extends StatefulWidget {
  const DeviceScreen({super.key});

  @override
  State<DeviceScreen> createState() => _DeviceScreenState();
}

class _DeviceScreenState extends State<DeviceScreen> {
  bool isSearching = true;          // 검색 중인지
  List<FoundDevice> devices = [];   // 찾은 기기 목록
  String? connectingName;           // 지금 연결 중인 기기 이름 (없으면 null)
  String? connectedName;            // 연결된 기기 이름 (없으면 null)

  static const fakeDevices = [
    FoundDevice(name: 'Hipper-Puang-01', battery: 82, isStrong: true),
    FoundDevice(name: 'Hipper-Puang-02', battery: 40, isStrong: false),
  ];

  @override
  void initState() {
    super.initState();
    startSearch();
  }

  // 검색 시작 → 2초 뒤 기기 2대 "발견"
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

  // 연결 → 1.5초 뒤 "연결됨"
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
      backgroundColor: Colors.white,
      body: SafeArea(   // 노치·상태바에 안 가리게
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

              // 안내 그림 자리 (나중에 푸앙이 이미지로 교체)
              Container(
                height: 160,
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F4F2),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Center(
                  child: Icon(Icons.phone_iphone, size: 80, color: Color(0xFF1F4FD1)),
                ),
              ),
              const SizedBox(height: 24),

              // "근처의 히퍼" + 오른쪽에 검색 중 표시
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('근처의 히퍼', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  if (isSearching)   // 검색 중일 때만 보여줌
                    const Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),   // 빙글빙글 로딩
                        ),
                        SizedBox(width: 6),
                        Text('검색 중…', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // 기기 목록 (남는 공간을 다 차지)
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
                          onConnect: () => connect(device),
                          onDisconnect: disconnect,
                        ),
                      ),
                  ],
                ),
              ),

              OutlinedButton(
                onPressed: isSearching ? null : startSearch,   // 검색 중엔 못 누르게 (null = 비활성)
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

// 기기 한 줄
class DeviceTile extends StatelessWidget {
  const DeviceTile({
    super.key,
    required this.device,
    required this.isConnecting,
    required this.isConnected,
    required this.onConnect,
    required this.onDisconnect,
  });

  final FoundDevice device;
  final bool isConnecting;
  final bool isConnected;
  final VoidCallback onConnect;      // VoidCallback = "값을 안 받는 함수" 타입
  final VoidCallback onDisconnect;

  @override
  Widget build(BuildContext context) {
    final dim = !device.isStrong;   // 신호 약하면 흐리게
    final signal = device.isStrong ? '강함' : '약함';
    final subText = isConnected
        ? '연결됨 · 배터리 ${device.battery}%'
        : '신호 $signal · 배터리 ${device.battery}%';

    // 상태에 따라 오른쪽 버튼이 달라짐
    Widget button;
    if (isConnecting) {
      button = const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2));
    } else if (isConnected) {
      button = OutlinedButton(onPressed: onDisconnect, child: const Text('해제'));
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
        border: Border.all(color: const Color(0xFFE4E4E0)),   // 테두리
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: const Color(0xFFF4F4F2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.smart_toy_outlined,
              color: dim ? const Color(0xFFBDBDB8) : const Color(0xFF1F4FD1),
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