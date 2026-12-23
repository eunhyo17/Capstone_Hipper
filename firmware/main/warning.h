// 충돌 위험 판단 모듈.
// 입력: 한 프레임의 검출 결과(박스들).  출력: 경고 단계(SAFE / CAUTION / DANGER).
// 주변장치와 독립된 판단 로직.
#pragma once
#include "warning_config.h"
#include "warning_level.h"

// 검출된 객체 하나. 좌표는 카메라 화면(320x240) 기준, (x1,y1)=왼쪽 위, (x2,y2)=오른쪽 아래.
typedef struct {
    int category; // 0 person, 1 pole, 2 obstacle
    float score;  // 신뢰도 0~1
    int x1, y1, x2, y2;
} warn_det_t;

typedef struct {
    warn_level_t level;     // 최종 경고 단계 (시간 조건까지 적용한 값). 모터는 이 값을 따릅니다
    warn_level_t raw_level; // 이번 프레임만 봤을 때의 단계
    bool changed;           // level이 직전 프레임과 달라졌으면 true
    int n_in_path;          // 이번 프레임에서 경로 안에 있는 객체 수
    bool has_object;        // 아래 필드가 유효한지 (이번 프레임에 가장 위험한 객체가 있는지)
    warn_det_t object;      // 이번 프레임에서 가장 위험한 객체
    bool in_path;           // 그 객체가 경로 안인지
} warn_result_t;

const char *warn_level_name(warn_level_t level);

// y 높이에서 통로의 절반 폭(px). 사람 판정용 통로를 스냅샷에 그릴 때도 씁니다.
int warn_path_half_width(int y, bool for_person);
// 객체가 진행 경로 안에 있는지
bool warn_in_path(const warn_det_t &d);
// 크기와 발밑 장애물 예외를 기준으로 객체의 가까움을 판단합니다.
warn_level_t warn_closeness(const warn_det_t &d);

class Warning {
public:
    // 프레임마다 한 번 호출합니다. dets가 비어 있으면 n = 0.
    warn_result_t update(const warn_det_t *dets, int n);

private:
    // "최근 ON_WINDOW 프레임 중 ON_COUNT번 이상이면 켜고, HOLD_FRAMES 연속 없으면 끈다"
    struct Filter {
        unsigned char hist[16] = {};
        int pos = 0;
        int miss = 0;
        bool on = false;
        bool update(bool hit, bool fast);
    };
    Filter m_caution, m_danger;
    warn_level_t m_prev = WARN_SAFE;
};
