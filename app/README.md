# 히퍼 앱 (Flutter, iOS)

현재 **iOS만 지원**합니다(`android/` 폴더가 없습니다).

## 주요 기능

- BLE로 히퍼 기기와 연결해 위험 경고 수신, 폰 알림
- 경고 기록과 리포트
- 지도: 위험 장소(같은 곳에서 10분 이상 간격으로 3번 방문하며 경고) 표시, 30m 안으로 다시 오면 미리 알림
- 알림 제외 구역: 주소 검색 또는 지도 길게 누르기, 반경 50~300m (10m 단위)

## 사용 패키지

| 패키지 | 용도 |
|---|---|
| `flutter_blue_plus` | BLE 연결 |
| `flutter_local_notifications`, `timezone` | 폰 알림 |
| `geolocator` | 위치 |
| `flutter_map`, `latlong2` | 지도 (OpenStreetMap) |
| `shared_preferences` | 설정·기록 저장 |
| `url_launcher` | iPhone 설정 화면 열기 |

주소 검색과 주소 표시는 OpenStreetMap Nominatim을 사용하며, 검색어와 길게 누른 좌표가 그 서버로 전송됩니다.

## 실행

Flutter(Dart 3.13.5 이상)와 Xcode가 필요합니다.

```
cd app
flutter pub get
flutter run
```
