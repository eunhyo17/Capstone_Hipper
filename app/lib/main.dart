import 'package:flutter/material.dart';
import 'models/alert_store.dart';
import 'screens/home_screen.dart';
import 'screens/report_screen.dart';
import 'screens/device_screen.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  await AlertStore.load();   // ← 저장된 경고 기록 불러오기
  runApp(const HipperApp());
}

class HipperApp extends StatelessWidget {
  const HipperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '히퍼',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1F4FD1)),
      home: const MainShell(),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int currentIndex = 0;

  final List<Widget> pages = const [
    HomeScreen(),
    ReportScreen(),
    DeviceScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: currentIndex, children: pages),
      bottomNavigationBar: NavigationBar(
        backgroundColor: Colors.white,
        selectedIndex: currentIndex,
        onDestinationSelected: (index) {
          setState(() {
            currentIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: '홈'),
          NavigationDestination(icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: '리포트'),
          NavigationDestination(icon: Icon(Icons.bluetooth), label: '기기'),
        ],
      ),
    );
  }
}