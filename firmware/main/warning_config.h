// 충돌 판단 임계값.
// [실측 필요]: 장착 높이와 각도에 따라 재보정 필요.
#pragma once

namespace warncfg {

// 박스 좌표의 기준 화면 크기 (카메라 QVGA)
constexpr int FRAME_W = 320;
constexpr int FRAME_H = 240;

// 진행 경로 (사다리꼴)
// 사용자가 걸어갈 길을 화면 위의 사다리꼴로 봅니다. 가까운 바닥(화면 아래)은 넓고 먼 곳(화면 위)은 좁습니다.
constexpr int PATH_CENTER_X = 160;      // 통로의 가운데 x. 카메라가 한쪽으로 치우쳐 달리면 고칩니다
constexpr int PATH_TOP_Y = 100;         // 이 y보다 위(먼 곳)는 통로 폭이 더 줄지 않습니다        [실측 필요]
constexpr int PATH_HALF_W_TOP = 25;     // PATH_TOP_Y에서 통로의 절반 폭(px)                       [실측 필요]
constexpr int PATH_HALF_W_BOTTOM = 110; // 화면 맨 아래에서 통로의 절반 폭(px)                      [실측 필요]
constexpr int PERSON_PATH_HALF_W_TOP = 12;    // 사람 감지용 통로 절반 폭. 촬영 기록으로 보정한 시험값
constexpr int PERSON_PATH_HALF_W_BOTTOM = 31;
constexpr float PATH_MIN_OVERLAP = 0.30f; // 박스 폭의 30% 이상이 통로에 걸치면 "경로 안"

// 객체 크기 기준
// 단안 카메라는 거리를 직접 못 잽니다. 가까울수록 박스가 커지는 것을 이용합니다.
// 사람은 키가 비슷해서 박스 높이를, 기둥은 위아래가 화면 밖으로 잘리므로 박스 폭을 봅니다.
// 같은 사람이 약 두 배 거리에서 보일 때의 높이를 목표로 기존 기준(90/115 px)을 절반으로 조정.
constexpr int PERSON_H_CAUTION = 45;  // 사람 박스 높이(px)가 이 이상이면 CAUTION [실측 필요]
constexpr int PERSON_H_DANGER = 58;   // 사람 박스 높이(px)가 이 이상이면 DANGER  [실측 필요]
constexpr int POLE_W_CAUTION = 14;    // 기둥 박스 폭(px)                                           [실측 필요]
constexpr int POLE_W_DANGER = 28;     //                                                           [실측 필요]
constexpr int OBST_H_CAUTION = 50;    // 장애물(킥보드, 라바콘 등) 박스 높이(px)                     [실측 필요]
constexpr int OBST_H_DANGER = 90;     //                                                           [실측 필요]
// 장애물 박스의 아래쪽이 이 y 이상이면 발밑 위험 후보로 봅니다.
constexpr int FOOT_Y_DANGER = 234;

// 시간 필터

constexpr int ON_WINDOW = 5;       // 최근 5프레임 중
constexpr int ON_COUNT = 2;        // 2번 이상 위험이면 경고 시작
constexpr int HOLD_FRAMES = 7;     // 위험이 7프레임(약 1초) 연속 없으면 경고 종료
constexpr float FAST_SCORE = 0.50f; // 크기 기준 DANGER는 이 점수 이상이면 즉시 경고

} // namespace warncfg
