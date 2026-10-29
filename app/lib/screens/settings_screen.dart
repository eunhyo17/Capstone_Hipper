import 'package:flutter/material.dart';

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
      body: const Center(child: Text('B가 채울 화면')),
    );
  }
}