# 히퍼 (Hipper)

걸으면서 폰을 보는 사람에게 앞 장애물을 알려 주는 폰 부착형 기기(푸앙이 모양)와 연동 앱.

최신 코드는 `main` 브랜치입니다.

## 동작 흐름

걷는 것을 감지(IMU) → 카메라 켜짐 → 보드에서 AI로 사람·기둥·장애물 검출 → 위험하면 BLE로 앱에 전달 → iPhone 알림

## 구성

- app/ : Flutter iOS 앱 (BLE로 히퍼와 연결, 경고 알림, 리포트, 위험 장소 지도, 기기 연결)
- ai/ : 검출 모델(ESPDet-Pico)과 학습·변환 노트북
- firmware/ : ESP32-S3 보드 펌웨어 (카메라·IMU, AI 검출, BLE 경고 전달)

## AI: 사람·기둥·장애물 검출

- 모델: Espressif ESPDet-Pico 구조를 우리 데이터로 학습 (직접 설계한 구조는 아닙니다)
- 검출 대상: 사람(person), 기둥(pole), 장애물(obstacle)
- 입력 288×224, 보드(ESP32-S3)에서 돌아가도록 INT8 변환
- 과정: 데이터 준비 → 학습 → INT8 변환 → 신뢰도 선택

모델 파일, 노트북, 학습 설정은 [ai/](ai/)에 있습니다.

## 앱 실행 방법

필요한 것: Mac, Flutter SDK, Xcode, iPhone(iOS) 실기기, 히퍼 보드(BLE 연결용)

0. 코드 받기

```
git clone https://github.com/eunhyo17/Capstone_Hipper.git
cd Capstone_Hipper
```

(또는 GitHub 첫 화면의 Code → Download ZIP으로 받아 압축을 풉니다.)

1. iPhone 설정 → 개인정보 보호 및 보안 → 개발자 모드 켜기 (재시작 필요)
2. iPhone을 Mac에 케이블로 연결하고 "이 컴퓨터를 신뢰"
3. 터미널에서 실행:

```
cd app
flutter pub get
flutter devices
flutter run --release -d <기기 ID>
```

4. 처음 실행 시 "신뢰할 수 없는 개발자"가 뜨면 설정 → 일반 → VPN 및 기기 관리 → 내 Apple ID → 신뢰
5. 앱에서 블루투스·알림·위치 권한을 허용

- 무료 Apple 계정으로 설치하면 약 7일 뒤 앱이 만료되어 다시 설치해야 합니다.
- iOS 시뮬레이터에서는 블루투스(BLE)를 쓸 수 없어 실기기가 필요합니다.
- 히퍼 보드가 없으면 연결·경고 기능은 확인할 수 없고, 화면 구성만 볼 수 있습니다.

## 앱 주요 기능

경고 알림 / 지켜 준 시간 / 리포트 / 위험 장소 지도 / 알림 제외 구역 / 재연결·상태 표시

## 사용한 오픈소스

Flutter, ESP-IDF, Espressif esp-detection·esp-dl·ESP-PPQ, Ultralytics, 지도 © OpenStreetMap contributors

## 팀

- 앱: 류은효, 임베디드: 이지형, AI: 조석훈
