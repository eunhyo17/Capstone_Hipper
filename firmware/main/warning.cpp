#include "warning.h"

using namespace warncfg;

const char *warn_level_name(warn_level_t level)
{
    switch (level) {
    case WARN_DANGER:
        return "DANGER";
    case WARN_CAUTION:
        return "CAUTION";
    default:
        return "SAFE";
    }
}

int warn_path_half_width(int y, bool for_person)
{
    const int top = for_person ? PERSON_PATH_HALF_W_TOP : PATH_HALF_W_TOP;
    const int bottom = for_person ? PERSON_PATH_HALF_W_BOTTOM : PATH_HALF_W_BOTTOM;
    if (y <= PATH_TOP_Y) {
        return top;
    }
    if (y >= FRAME_H - 1) {
        return bottom;
    }
    // PATH_TOP_Y와 화면 맨 아래 사이는 직선으로 넓어집니다 (원근).
    return top + (bottom - top) * (y - PATH_TOP_Y) / (FRAME_H - 1 - PATH_TOP_Y);
}

bool warn_in_path(const warn_det_t &d)
{
    // 박스 하단 높이에서 박스 전체 폭을 비교해 몸의 좌우 범위를 반영합니다.
    int half = warn_path_half_width(d.y2, d.category == 0);
    int left = PATH_CENTER_X - half;
    int right = PATH_CENTER_X + half;
    int overlap_l = d.x1 > left ? d.x1 : left;
    int overlap_r = d.x2 < right ? d.x2 : right;
    int overlap = overlap_r - overlap_l + 1;
    int width = d.x2 - d.x1 + 1;
    if (overlap <= 0 || width <= 0) {
        return false;
    }
    // 박스 폭의 일정 비율 이상이 통로에 걸치거나, 통로가 박스 안에 통째로 들어가면 경로 안
    return overlap >= (int)(width * PATH_MIN_OVERLAP) || overlap >= right - left + 1;
}

warn_level_t warn_closeness(const warn_det_t &d)
{
    int w = d.x2 - d.x1 + 1;
    int h = d.y2 - d.y1 + 1;
    int size, caution, danger;
    if (d.category == 0) { // person: 높이
        size = h, caution = PERSON_H_CAUTION, danger = PERSON_H_DANGER;
    } else if (d.category == 1) { // pole: 폭
        size = w, caution = POLE_W_CAUTION, danger = POLE_W_DANGER;
    } else { // obstacle: 높이
        size = h, caution = OBST_H_CAUTION, danger = OBST_H_DANGER;
    }
    // 화면 맨 아래에 닿은 낮은 장애물도 발밑 위험 후보로 포함한다.
    const bool at_feet = d.category == 2 && d.y2 >= FOOT_Y_DANGER;
    if (size >= danger || at_feet) {
        return WARN_DANGER;
    }
    if (size >= caution) {
        return WARN_CAUTION;
    }
    return WARN_SAFE;
}

bool Warning::Filter::update(bool hit, bool fast)
{
    hist[pos] = hit ? 1 : 0;
    pos = (pos + 1) % ON_WINDOW;
    int sum = 0;
    for (int i = 0; i < ON_WINDOW; i++) {
        sum += hist[i];
    }
    miss = hit ? 0 : (miss < HOLD_FRAMES ? miss + 1 : HOLD_FRAMES);
    if (!on && (sum >= ON_COUNT || fast)) {
        on = true;
    }
    if (on && miss >= HOLD_FRAMES) {
        on = false;
    }
    return on;
}

warn_result_t Warning::update(const warn_det_t *dets, int n)
{
    warn_result_t r = {};
    r.raw_level = WARN_SAFE;
    bool fast = false;

    // 위험도, 즉시 경고 조건, 박스 하단 순으로 후보를 선택한다.
    for (int i = 0; i < n; i++) {
        const auto &object = dets[i];
        const bool in_path = warn_in_path(object);
        const warn_level_t lvl = in_path ? warn_closeness(object) : WARN_SAFE;
        // 화면 하단 위치만으로 위험이 된 낮은 장애물은 시간 필터로 재확인한다.
        const bool foot_only = object.category == 2 &&
                               object.y2 - object.y1 + 1 < OBST_H_DANGER;
        const bool fast_candidate = lvl == WARN_DANGER && object.score >= FAST_SCORE && !foot_only;
        if (in_path) {
            r.n_in_path++;
        }
        const bool eligible = lvl >= WARN_CAUTION;
        const bool current_eligible = r.raw_level >= WARN_CAUTION;
        bool better = !r.has_object;
        if (r.has_object) {
            if (eligible != current_eligible) {
                better = eligible;
            } else if (lvl != r.raw_level) {
                better = lvl > r.raw_level;
            } else if (fast_candidate != fast) {
                better = fast_candidate;
            } else if (eligible && object.y2 != r.object.y2) {
                better = object.y2 > r.object.y2;
            } else if (in_path != r.in_path) {
                better = in_path;
            } else {
                better = object.score > r.object.score;
            }
        }
        if (better) {
            r.has_object = true;
            r.object = object;
            r.in_path = in_path;
            r.raw_level = lvl;
            fast = fast_candidate;
        }
    }

    // 2) 시간 조건: 깜빡임을 걸러 최종 단계 결정
    bool caution_on = m_caution.update(r.raw_level >= WARN_CAUTION, fast);
    bool danger_on = m_danger.update(r.raw_level >= WARN_DANGER, fast);
    r.level = danger_on ? WARN_DANGER : (caution_on ? WARN_CAUTION : WARN_SAFE);
    r.changed = r.level != m_prev;
    m_prev = r.level;
    return r;
}

