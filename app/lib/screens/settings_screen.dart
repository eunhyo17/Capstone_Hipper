import 'package:flutter/material.dart';
import '../models/app_settings.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F4F2),
      appBar: AppBar(
        title: const Text('설정'),
        backgroundColor: const Color(0xFFF4F4F2),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          _SectionTitle('경고 방식'),
          SizedBox(height: 10),
          _AlertModePicker(),
          SizedBox(height: 28),
          _SectionTitle('촬영 표시등 색'),
          SizedBox(height: 10),
          LedColorPicker(),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold));
  }
}

// 경고 방식 선택 (히퍼 진동만 / 히퍼 진동 + 폰 알림)
class _AlertModePicker extends StatelessWidget {
  const _AlertModePicker();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppSettings.phoneAlert,
      builder: (context, phoneAlert, _) {
        return Column(
          children: [
            _ModeTile(
              title: '히퍼 진동만',
              subtitle: '히퍼만 울려요',
              selected: !phoneAlert,
              onTap: () => AppSettings.phoneAlert.value = false,
            ),
            const SizedBox(height: 10),
            _ModeTile(
              title: '히퍼 진동 + 폰 알림',
              subtitle: '히퍼가 울리고 폰에도 알림이 와요',
              selected: phoneAlert,
              onTap: () => AppSettings.phoneAlert.value = true,
            ),
          ],
        );
      },
    );
  }
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFE3EAFB) : Colors.white,
          border: Border.all(color: selected ? const Color(0xFF3F4A7A) : const Color(0xFFE4E4E0)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: selected ? const Color(0xFF3F4A7A) : const Color(0xFF8F8F8A),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 12, color: Color(0xFF5F5F5A))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// 촬영 표시등 색: 무지개 바를 누르거나 끌어서 고르기 (AppSettings.ledHue, 0~360)
class LedColorPicker extends StatelessWidget {
  const LedColorPicker({super.key});

  static const double _barHeight = 18;
  static const double _thumbSize = 28;

  // 360도는 다시 빨강이라, 바는 자홍(300도)까지만 보여준다
  static const double _maxHue = 300;

  static final _rainbow = [
    for (var h = 0; h <= _maxHue; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
  ];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: AppSettings.ledHue,
      builder: (context, hue, _) {
        final color = HSVColor.fromAHSV(1, hue, 1, 1).toColor();
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xFFE4E4E0)),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  const Text('촬영 중일 때 히퍼 불빛 색', style: TextStyle(fontSize: 13, color: Color(0xFF5F5F5A))),
                ],
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final track = constraints.maxWidth - _thumbSize;
                  void update(double dx) {
                    AppSettings.ledHue.value = ((dx - _thumbSize / 2) / track).clamp(0.0, 1.0) * _maxHue;
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (d) => update(d.localPosition.dx),
                    onHorizontalDragUpdate: (d) => update(d.localPosition.dx),
                    child: SizedBox(
                      height: _thumbSize,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(
                            height: _barHeight,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(_barHeight / 2),
                              gradient: LinearGradient(colors: _rainbow),
                            ),
                          ),
                          Positioned(
                            left: (hue / _maxHue).clamp(0.0, 1.0) * track,
                            child: Container(
                              width: _thumbSize,
                              height: _thumbSize,
                              decoration: BoxDecoration(
                                color: color,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 3),
                                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
