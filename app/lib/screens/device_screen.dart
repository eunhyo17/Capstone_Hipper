import 'package:flutter/material.dart';

// 기기 화면 (블루투스 연결은 7단계에서 채울 예정)
class DeviceScreen extends StatelessWidget {
  const DeviceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F2),
      appBar: AppBar(
        title: const Text('기기'),
        backgroundColor: const Color(0xFFF4F4F2),
      ),
      body: const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bluetooth_searching, size: 48, color: Color(0xFF1F4FD1)),
            SizedBox(height: 12),
            Text('블루투스 연결 화면은 7단계에서 만들어요'),
          ],
        ),
      ),
    );
  }
}