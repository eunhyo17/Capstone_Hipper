// PC에서 검출 박스만 주입해 판단 결과를 확인한다. 주변장치는 사용하지 않는다.
#include "warning.h"
#include <cassert>
#include <cstdio>

int main()
{
    Warning state;
    warn_det_t person{0, 0.6f, 140, 55, 180, 220};
    warn_det_t side{0, 0.6f, 290, 55, 319, 220};
    warn_det_t pole{1, 0.4f, 150, 80, 168, 220};
    warn_det_t foot{2, 0.7f, 150, 220, 170, 238};
    assert(state.update(&side, 1).level == WARN_SAFE);
    assert(state.update(&person, 1).level == WARN_DANGER);
    for (int i = 1; i < warncfg::HOLD_FRAMES; ++i) {
        assert(state.update(nullptr, 0).level == WARN_DANGER);
    }
    assert(state.update(nullptr, 0).level == WARN_SAFE);
    assert(state.update(&pole, 1).level == WARN_SAFE);
    assert(state.update(&pole, 1).level == WARN_CAUTION);

    // Recorded frames 0024 and 0042 from the person path calibration.
    const warn_det_t approaching_person{0, 0.73f, 123, 61, 158, 175};
    const warn_det_t passing_person{0, 0.62f, 164, 51, 234, 172};
    assert(warn_path_half_width(175, true) == 22);
    assert(warn_in_path(approaching_person));
    assert(!warn_in_path(passing_person));
    Warning person_state;
    assert(person_state.update(&passing_person, 1).raw_level == WARN_SAFE);
    assert(person_state.update(&approaching_person, 1).level == WARN_DANGER);

    Warning foot_state;
    assert(foot_state.update(&foot, 1).raw_level == WARN_DANGER);
    assert(foot_state.update(nullptr, 0).level == WARN_SAFE);
    assert(foot_state.update(&foot, 1).level == WARN_DANGER);

    Warning mixed_state;
    const warn_det_t mixed[] = {foot, person};
    const auto mixed_warning = mixed_state.update(mixed, 2);
    assert(mixed_warning.level == WARN_DANGER && mixed_warning.object.category == 0);
    Warning priority_state;
    const warn_det_t lower_caution{1, 0.4f, 150, 80, 168, 230};
    const warn_det_t priority[] = {lower_caution, person};
    const auto priority_warning = priority_state.update(priority, 2);
    assert(priority_warning.level == WARN_DANGER && priority_warning.object.category == 0);
    puts("PASS: off-path, fast danger, hold, release, caution, near-foot danger");
}
