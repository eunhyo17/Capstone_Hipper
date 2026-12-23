# HIPPER Integrated Firmware

ESP32-S3 기반 보행 중 장애물 감지 및 경고 펌웨어.

## 하드웨어

- Seeed Studio XIAO ESP32S3 Sense (8 MB flash, 8 MB Octal PSRAM)
- OV3660 카메라 (OV2640 및 OV5640 초기화/대기 처리도 지원)
- MPU6050: SDA D4(GPIO5), SCL D5(GPIO6), I2C0, 주소 0x68/0x69
- 진동 모터: D1(GPIO2), WS2812B RGB LED: D0(GPIO1), 보드 LED: GPIO21(Active LOW)
- 배터리 전원

## 빌드 및 실행

ESP-IDF 5.4.x (5.4.4 기준) 터미널에서 firmware/ 디렉터리로 이동한다.
의존성은 ESP-IDF Component Manager가 dependencies.lock에 따라 설치한다.

```sh
idf.py set-target esp32s3
idf.py build
idf.py -p COM7 flash monitor
```

COM7은 예시이며 PC에서 확인한 실제 포트로 변경한다.
Linux/macOS에서는 /dev/ttyACM0 등의 장치 경로를 사용한다.

## 동작 흐름

1. 부팅 후 MPU6050 읽기 태스크와 BLE 서비스를 시작한다.
2. MPU6050의 가속도 데이터를 20 ms 간격으로 수집하며 보행 여부를 판단한다.
3. 유효한 IMU 샘플이 있고 보행이 감지되면 ACTIVE 상태에서 카메라/AI 추론을 시작한다.
4. 320×240 RGB565 프레임을 288×224 RGB로 변환하고 ESPDet 모델로 사람/기둥/장애물을 검출한다.
5. 객체의 박스와 이동 경로 겹침, 크기, 시간 필터를 이용해 위험도를 판단한다.
6. DANGER 발생 시 진동 모터를 500 ms 작동하고 BLE 구독 중이면 앱에 경고를 전송한다.
7. 정지 상태가 10초간 지속되거나 IMU 샘플이 유효하지 않으면 IDLE로 돌아가 카메라/추론을 중단한다.
8. 앱의 수동 OFF는 보행 감지보다 우선하며 BLE는 유지된다.

## 주요 설정

| 항목 | 설정 |
|---|---|
| 보행 샘플링 | 50 Hz (20 ms), 50샘플 단위 |
| 보행 감지 | RMS 0.060 g, 연속 3회; 리듬 또는 지속적 움직임 조건도 적용 |
| IMU 유효성 | 최근 500 ms 내 정상 샘플 |
| 정지 타임아웃 | 10초 |
| AI 신뢰도 | 사람 0.35 / 기둥 0.30 / 장애물 0.20 |
| NMS | 0.70 |
| 경로 및 위험 임계값 | main/warning_config.h |
| 외부 RGB 채널 최대 출력 | 30/255 |

warning_config.h의 [실측 필요] 임계값(경로 폭 및 박스 크기)은 실제 장착 높이와 각도에서 실측 및 보정이 필요하다. 단안 카메라로 실제 거리를 측정하지 않으며 BLE 경고의 거리 필드는 고정 예시값(10 dm)이다.

## 파일 구성

- main/app_main.cpp: 카메라, ESP-DL 추론, 상태 전환에 따른 추론 제어
- main/mpu6050.cpp: IMU 통신 및 보행 감지
- main/warning.cpp, warning_config.h: 충돌 위험 판단
- main/ble_server.c, protocol.c: BLE 통신 및 경고
- main/s4_outputs.c, alert_output.cpp: 진동 모터 및 LED
- main/models/: 사용한 ESP-DL 모델
- tests/: PC에서 실행하는 위험 판단 단위 테스트
- tools/snapshot.py: USB 디버그용 캡처/라이브 뷰 (COM7은 예시)

정상 제출 빌드에서는 MPU 우회 및 시간 기반 자동 ACTIVE 데모를 제외했다.
wifi_live.cpp 및 camera_indicator.cpp는 별도 실험용 참고 소스로, 정상 빌드에 포함되지 않는다. Wi-Fi 설정은 YOUR_SSID/YOUR_PASSWORD 자리표시자다.

## 테스트

```sh
g++ -std=c++17 -Imain main/warning.cpp tests/warning_test.cpp -o warning_test
```

Windows는 .exe로 실행한다. 실제 카메라, IMU, BLE, 진동 모터의 동작은 하드웨어를 연결해 확인해야 한다.
