#include "../src/annex_b.h"
#include <cassert>

using namespace droidscreen;

int main() {
    bool key = false;
    std::vector<uint8_t> avc{0,0,0,2,0x0c,0xff, 0,0,0,2,0x65,6, 0,0,0,1,0x01};
    assert(convert_access_unit(avc, false, key) && key);
    assert((avc == std::vector<uint8_t>{0,0,0,1,0x65,6, 0,0,0,1,0x01}));
    std::vector<uint8_t> hevc{0,0,0,2,38,1, 0,0,0,2,76,1};
    assert(convert_access_unit(hevc, true, key) && key);
    assert((hevc == std::vector<uint8_t>{0,0,0,1,38,1}));
    std::vector<uint8_t> delta{0,0,0,2,2,1};
    assert(convert_access_unit(delta, true, key) && !key);
    for (auto bad : std::vector<std::vector<uint8_t>>{
             {}, {0,0,0}, {0,0,0,0}, {0,0,0,4,5}, {255,255,255,255,5},
             {0,0,0,1,5,1}, {0,0,0,1,12}, {0,0,0,1,7}}) {
        assert(!convert_access_unit(bad, false, key));
    }
    std::vector<uint8_t> shortHeader{0,0,0,1,38};
    assert(!convert_access_unit(shortHeader, true, key));
}
