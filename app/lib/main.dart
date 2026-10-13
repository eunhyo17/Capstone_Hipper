import 'package:flutter/material.dart';
import 'screens/home_screen.dart';
import 'screens/report_screen.dart';
import 'screens/device_screen.dart';

void main() {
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

// 아래 탭 + 지금 선택된 화면을 보여주는 틀
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int currentIndex = 0;   // 0 = 홈, 1 = 리포트, 2 = 기기

  final List<Widget> pages = const [
    HomeScreen(),
    ReportScreen(),
    DeviceScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack: 화면 3개를 겹쳐 두고 지금 번호만 보여줌
      // → 탭을 옮겨 다녀도 홈의 경고 목록이 사라지지 않음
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