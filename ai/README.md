# AI: 사람·기둥·장애물 검출 모델

## 모델

- Espressif의 **ESPDet-Pico** 구조([esp-detection](https://github.com/espressif/esp-detection))를 우리 데이터로 학습했습니다. 직접 설계한 구조가 아닙니다.
- 클래스 3개: `person`, `pole`, `obstacle`
- 입력: 288×224 (가로×세로). 보드는 320×240 화면 전체를 비율과 상관없이 이 크기로 줄여 넣습니다.
- 파일: [`models/hipper_s3_224x288_final_D.espdl`](models/hipper_s3_224x288_final_D.espdl) (보드용 INT8)

## INT8 변환

ESP-PPQ로 양자화했습니다. 민감한 8개 층만 16비트로 유지했습니다.

## 학습 설정

| 항목 | 값 |
|---|---|
| 옵티마이저 | AdamW (lr0 0.001429, momentum 0.9) |
| 스케줄 | 코사인 (`cos_lr=True`, `lrf 0.01`) |
| imgsz | 288 |
| 증강 | mosaic, `close_mosaic 15` |
| ultralytics | 8.4.218 고정 |

## 사용 신뢰도

| person | pole | obstacle |
|---|---|---|
| 0.35 | 0.30 | 0.20 |

## 개선 방향

- 먼 물체와 가는 기둥 검출 개선

## 데이터

사진 데이터는 저장소에 올리지 않았습니다. 필요하면 팀 드라이브로 문의해 주세요.

## 코드

[`hipper_data_final.ipynb`](hipper_data_final.ipynb): Google Colab에서 데이터 준비, 학습, INT8 변환, 신뢰도 선택까지 실행한 노트북입니다. 데이터와 이전 단계 가중치는 팀 드라이브에 있습니다.

## 추후 추가할 파일

- 평가 스크립트: `check_leak.py`, `eval_by_size.py`
