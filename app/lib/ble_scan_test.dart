import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

// 블루투스 검색 테스트용 (실제 앱 아님)
void main() => runApp(const MaterialApp(home: BleScanTest()));

class BleScanTest extends StatefulWidget {
  const BleScanTest({super.key});

  @override
  State<BleScanTest> createState() => _BleScanTestState();
}

class _BleScanTestState extends State<BleScanTest> {
  List<ScanResult> results = [];
  bool scanning = false;
  BluetoothAdapterState adapter = BluetoothAdapterState.unknown;
  String? error;

  StreamSubscription? _adapterSub;
  StreamSubscription? _scanSub;
  StreamSubscription? _scanningSub;

  @override
  void initState() {
    super.initState();
    // 블루투스 켜짐/꺼짐 상태 지켜보기
    _adapterSub = FlutterBluePlus.adapterState.listen((s) {
      if (mounted) setState(() => adapter = s);
    });
    // 검색 결과가 올 때마다 목록 갱신
    _scanSub = FlutterBluePlus.onScanResults.listen((r) {
      if (mounted) setState(() => results = r);
    });
    // 검색 중인지 지켜보기
    _scanningSub = FlutterBluePlus.isScanning.listen((s) {
      if (mounted) setState(() => scanning = s);
    });
  }

  @override
  void dispose() {
    _adapterSub?.cancel();
    _scanSub?.cancel();
    _scanningSub?.cancel();
    super.dispose();
  }

  Future<void> startScan() async {
    setState(() {
      error = null;
      results = [];
    });
    try {
      await FlutterBluePlus.startScan(timeout: const Duration(seconds: 8));
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  String nameOf(ScanResult r) {
    if (r.device.platformName.isNotEmpty) return r.device.platformName;
    if (r.advertisementData.advName.isNotEmpty) return r.advertisementData.advName;
    return '(이름 없음)';
  }

  @override
  Widget build(BuildContext context) {
    // 신호 센 순서로 정렬 (rssi는 0에 가까울수록 센 신호)
    final sorted = [...results]..sort((a, b) => b.rssi.compareTo(a.rssi));

    return Scaffold(
      appBar: AppBar(title: const Text('블루투스 검색 테스트')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('블루투스 상태: ${adapter.name}'),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: scanning ? null : startScan,
              child: Text(scanning ? '검색 중… (8초)' : '검색 시작'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
            const SizedBox(height: 8),
            Text('찾은 기기 ${sorted.length}개'),
            const SizedBox(height: 4),
            Expanded(
              child: ListView(
                children: [
                  for (final r in sorted)
                    ListTile(
                      dense: true,
                      title: Text(
                        nameOf(r),
                        style: TextStyle(
                          fontWeight: nameOf(r) == 'Hipper' ? FontWeight.bold : FontWeight.normal,
                          color: nameOf(r) == 'Hipper' ? Colors.blue : null,
                        ),
                      ),
                      subtitle: Text(r.device.remoteId.str),
                      trailing: Text('${r.rssi} dBm'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}