#pragma once

#include <cstdint>
#include <cstring>
#include <vector>

namespace droidscreen {

// VideoToolbox supplies four-byte big-endian lengths. Convert once in the
// scratch buffer and omit filler units, which carry no picture information.
inline bool convert_access_unit(std::vector<uint8_t>& bytes, bool hevc, bool& key) {
    size_t read = 0, write = 0;
    bool picture = false;
    key = false;
    while (read < bytes.size()) {
        if (bytes.size() - read < 4) return false;
        auto p = bytes.data() + read;
        const size_t length = (uint32_t(p[0]) << 24) | (uint32_t(p[1]) << 16)
                            | (uint32_t(p[2]) << 8) | p[3];
        read += 4;
        if (length < (hevc ? 2u : 1u) || length > bytes.size() - read) return false;
        const unsigned type = hevc ? (p[4] >> 1) & 63 : p[4] & 31;
        if (type != (hevc ? 38u : 12u)) {
            picture |= hevc ? type <= 31 : (type >= 1 && type <= 5);
            key |= hevc ? (type >= 16 && type <= 21) : type == 5;
            bytes[write++] = 0;
            bytes[write++] = 0;
            bytes[write++] = 0;
            bytes[write++] = 1;
            if (write != read)
                std::memmove(bytes.data() + write, bytes.data() + read, length);
            write += length;
        }
        read += length;
    }
    bytes.resize(write);
    return picture;
}

} // namespace droidscreen
