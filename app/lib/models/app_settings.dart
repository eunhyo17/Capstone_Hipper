import 'package:flutter/material.dart';

// 여러 화면이 같이 쓰는 설정값 (값이 바뀌면 이걸 보고 있는 화면이 자동으로 다시 그려짐)
class AppSettings {
  static final isOn = ValueNotifier<bool>(true);         // 감시 ON/OFF
  static final phoneAlert = ValueNotifier<bool>(true);   // true = 히퍼 진동 + 폰 알림, false = 히퍼 진동만
  static final ledHue = ValueNotifier<double>(200);      // 촬영 표시등 색 (0~360)
}