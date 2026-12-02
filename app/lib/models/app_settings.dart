import 'package:flutter/material.dart';

// 히퍼가 알려주는 상태
enum DeviceState {
  connected,     // 정상 연결
  resting,       // 걷지 않거나 주머니 속이라 자동으로 쉬는 중
  reconnecting,  // 연결 끊김 · 다시 연결 중
}

// 여러 화면이 같이 쓰는 설정값 (값이 바뀌면 이걸 보고 있는 화면이 자동으로 다시 그려짐)
class AppSettings {
  static final isOn = ValueNotifier<bool>(true);         // 안전 지킴이 ON/OFF (사용자)
  static final phoneAlert = ValueNotifier<bool>(true);   // true = 히퍼 진동 + 폰 알림, false = 히퍼 진동만
  static final ledHue = ValueNotifier<double>(200);      // 촬영 표시등 색 (0~360)

  // 히퍼 상태 (지금은 시연용 버튼으로 바꾸고, 나중엔 블루투스 메시지로 바꿈)
  static final deviceState = ValueNotifier<DeviceState>(DeviceState.connected);

  // 히퍼 배터리 % (아직 못 받았으면 null → 화면에 "--" 표시)
  static final battery = ValueNotifier<int?>(null);
}