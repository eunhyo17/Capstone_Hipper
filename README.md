# 히퍼 (Hipper)

걸으면서 폰을 보는 사람에게 앞의 위험(사람·기둥·장애물)을 알려 주는 웨어러블 기기와 앱입니다. 시각장애인 보조용 기기가 아닙니다.

## 문제와 해결

폰 화면을 보며 걸으면 앞을 놓쳐 사람이나 기둥에 부딪힐 수 있습니다. 히퍼는 폰에 꽂는 작은 카메라 기기가 대신 앞을 보고, 위험하면 진동과 앱 알림으로 알려 줍니다. 영상은 기기 안에서 바로 분석합니다.

## 전체 흐름

1. IMU(MPU6050)로 걷는 중인지 판단
2. 걷는 중이면 카메라 켜짐
3. ESP32-S3에서 AI가 사람·기둥·장애물 검출
4. 위험하면 BLE로 앱에 전달 (기기는 진동)
5. iOS 앱이 알림 표시

## 폴더 안내

| 폴더 | 내용 |
|---|---|
| [app](app) | Flutter iOS 앱 |
| [ai](ai) | 검출 모델, 학습·변환 코드 |
| [docs](docs) | 문서 (추후 추가) |
| firmware | ESP32-S3 펌웨어 (추가 예정) |

## 한계와 개선 방향

- 먼 물체와 가는 기둥을 잘 놓칩니다. → 데이터를 늘리고 입력 방식을 개선합니다.
- 카메라 한 대로는 실제 거리를 재지 못해 박스 크기로 가까움을 추정합니다. → 착용 높이와 각도에 맞춘 기준값 실측이 필요합니다.
- 앱은 iOS만 지원합니다.

## 사용 라이브러리

| 라이브러리 | 라이선스 |
|---|---|
| [Flutter](https://github.com/flutter/flutter) | BSD-3-Clause |
| [ESP-IDF](https://github.com/espressif/esp-idf) | Apache-2.0 |
| [esp-detection](https://github.com/espressif/esp-detection) | AGPL-3.0 |
| [esp-dl](https://github.com/espressif/esp-dl) | MIT |
| [ESP-PPQ](https://github.com/espressif/esp-ppq) | Apache-2.0 |
| [ultralytics](https://github.com/ultralytics/ultralytics) | AGPL-3.0 |

지도와 주소 검색은 [OpenStreetMap](https://www.openstreetmap.org/copyright) 데이터를 사용합니다.

## 팀

팀원: (추가 예정)
