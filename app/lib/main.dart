import 'dart:ui';
import 'package:flutter/material.dart';
import 'models/alert_store.dart';
import 'models/app_settings.dart';
import 'screens/home_screen.dart';
import 'screens/report_screen.dart';
import 'screens/device_screen.dart';
import 'screens/map_screen.dart';
import 'services/notification_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  await AlertStore.load();   // 저장된 경고 기록 불러오기
  await AppSettings.load();  // 저장된 설정(안전 지킴이·경고 방식·표시등 색) 불러오기
  runApp(const HipperApp());
}

class HipperApp extends StatelessWidget {
  const HipperApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '히퍼',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF1F4FD1),
        // 상단바 제목: 크고 굵게
        appBarTheme: const AppBarTheme(
          titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF1B1B1A)),
        ),
      ),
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
    MapScreen(),
    DeviceScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,   // 화면 내용이 하단바 뒤까지 이어지게 (그래야 비쳐 보임)
      body: IndexedStack(index: currentIndex, children: pages),
      bottomNavigationBar: FloatingTabBar(
        currentIndex: currentIndex,
        onTap: (index) {
          setState(() {
            currentIndex = index;
          });
        },
      ),
    );
  }
}

// 탭 1개의 정보 (아이콘 2종 + 글자)
class TabInfo {
  const TabInfo(this.icon, this.selectedIcon, this.label);

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

// 가운데 떠 있는 반투명 하단바
class FloatingTabBar extends StatelessWidget {
  const FloatingTabBar({super.key, required this.currentIndex, required this.onTap});

  final int currentIndex;
  final ValueChanged<int> onTap;   // 몇 번째 탭을 눌렀는지 알려주는 함수

  static const tabs = [
    TabInfo(Icons.home_outlined, Icons.home, '홈'),
    TabInfo(Icons.bar_chart_outlined, Icons.bar_chart, '리포트'),
    TabInfo(Icons.map_outlined, Icons.map, '지도'),
    TabInfo(Icons.bluetooth, Icons.bluetooth, '기기'),
  ];

  static const selectedColor = Color(0xFF1F4FD1);
  static const normalColor = Color(0xFF1B1B1A);

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,   // 가운데 정렬
        children: [
          // 바깥: 옅은 그림자
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(40),
              boxShadow: const [
                BoxShadow(color: Color(0x1F000000), blurRadius: 20, offset: Offset(0, 6)),
              ],
            ),
            // 알약 모양으로 자르기
            child: ClipRRect(
              borderRadius: BorderRadius.circular(40),
              // 뒤에 있는 화면을 흐리게 (유리 느낌)
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.7),   // 70% 흰색 = 반투명
                    borderRadius: BorderRadius.circular(40),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.8)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,   // 내용만큼만 차지 (화면 전체 X)
                    children: [
                      for (int i = 0; i < tabs.length; i++)
                        _TabButton(
                          info: tabs[i],
                          selected: i == currentIndex,
                          onTap: () => onTap(i),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({required this.info, required this.selected, required this.onTap});

  final TabInfo info;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? FloatingTabBar.selectedColor : FloatingTabBar.normalColor;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,   // 빈 곳을 눌러도 눌리게
      onTap: onTap,
      // 선택되면 회색 알약 배경이 부드럽게 나타남
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 80,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? const Color(0x14000000) : Colors.transparent,
          borderRadius: BorderRadius.circular(32),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(selected ? info.selectedIcon : info.icon, color: color, size: 26),
            const SizedBox(height: 2),
            Text(
              info.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}