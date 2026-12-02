import 'package:flutter/material.dart';

// 히퍼 상태
enum DeviceState {
  disconnected,  // 연결 안 됨 (처음 켰을 때, 또는 사용자가 직접 연결을 끊었을 때)
  connected,     // 정상 연결 · 지키는 중
  resting,       // 걷지 않거나 주머니 속이라 자동으로 쉬는 중
  reconnecting,  // 연결이 갑자기 끊겨서 다시 연결하는 중
}

// 여러 화면이 같이 쓰는 설정값 (값이 바뀌면 이걸 보고 있는 화면이 자동으로 다시 그려짐)
class AppSettings {
  static final isOn = ValueNotifier<bool>(true);         // 안전 지킴이 ON/OFF (사용자)
  static final phoneAlert = ValueNotifier<bool>(true);   // true = 히퍼 진동 + 폰 알림, false = 히퍼 진동만
  static final ledHue = ValueNotifier<double>(200);      // 촬영 표시등 색 (0~360)

  // 히퍼 상태: 앱을 켜면 아직 연결 전이므로 '연결 안 됨'에서 시작
  static final deviceState = ValueNotifier<DeviceState>(DeviceState.disconnected);

  // 히퍼 배터리 % (아직 못 받았으면 null → 화면에 "--" 표시)
  static final battery = ValueNotifier<int?>(null);
}