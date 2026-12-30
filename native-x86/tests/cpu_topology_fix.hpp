#pragma once
#include "profile_detector.hpp"
#include <cstddef>
#include <cstdint>
#include <cstring>

namespace diesel2 {
// Intel CPUID.04H:EAX[31:26] is an unsigned six-bit ID-count field.
// Diesel incorrectly arithmetic-shifts it before adding one in these
// three positively identified compiler layouts. A count field of 63
// becomes -1/0, and the subsequent unsigned DIV raises #DE.
// Only the ModR/M byte of the verified instruction is changed.
struct CpuDivPattern {
    const char* block; size_t size; size_t opcode;
    size_t jump; const char* target; size_t targetSize;
};
inline constexpr CpuDivPattern cpuDivPatterns[] = {
    // U70–78, EBP-frame.
    {"\x83\x7d\x44\x04\x0f\x82\x51\xfe\xff\xff\x8b\x5d\x90\xc1\xfb\x1a\x43\xe9\x47\xfe\xff\xff",22,14,17,
     "\x33\xd2\x8b\xc6\xf7\xf3\x33\xd2",8},
    // U79, alternate stack frame.
    {"\x83\x7d\xcc\x04\x0f\x82\x19\xfe\xff\xff\x8b\x5d\x84\xc1\xfb\x1a\x43\xe9\x0f\xfe\xff\xff",22,14,17,
     "\x33\xd2\x8b\xc6\xf7\xf3\x83\x7d\xcc\x04",10},
    // U109.1/U152: ESP-frame, ECX divisor.
    {"\x83\x7c\x24\x38\x04\x0f\x82\x74\xfe\xff\xff\x8b\x4c\x24\x74\xc1\xf9\x1a\x41\xe9\x69\xfe\xff\xff",24,16,19,
     "\x33\xd2\x8b\xc6\xf7\xf1\x33\xff",8},
};
enum class CpuDivStatus { NotFound, NeedsFix, AlreadyFixed, Ambiguous };
struct CpuDivPatch {
    CpuDivStatus status = CpuDivStatus::NotFound;
    const uint8_t* address = nullptr;
    uint8_t expected = 0, replacement = 0;
};
inline CpuDivPatch FindCpuDivPatch(const std::vector<ExecSection>& sections) {
    CpuDivPatch found;
    for (const auto& s : sections) {
        if (!s.bytes) continue;
        for (const auto& p : cpuDivPatterns) {
            if (s.size < p.size) continue;
            const uint8_t expected=static_cast<uint8_t>(p.block[p.opcode]);
            const uint8_t replacement=static_cast<uint8_t>(expected & ~0x10u);
            for (size_t i=0; i<=s.size-p.size; ++i) {
                if (s.bytes[i]!=static_cast<uint8_t>(p.block[0])) continue;
                const auto byte=s.bytes[i+p.opcode];
                if (byte!=expected && byte!=replacement) continue;
                if (std::memcmp(s.bytes+i,p.block,p.opcode) ||
                    std::memcmp(s.bytes+i+p.opcode+1,p.block+p.opcode+1,p.size-p.opcode-1)) continue;
                // Verify the relative jump really lands at the matching DIV;
                // both instructions and destination must be in this executable section.
                const auto* d=s.bytes+i+p.jump+1;
                uint32_t rel=uint32_t(d[0]) | uint32_t(d[1])<<8 | uint32_t(d[2])<<16 | uint32_t(d[3])<<24;
                const int64_t displacement=rel & 0x80000000u ? int64_t(rel)-0x100000000ll : int64_t(rel);
                const int64_t dest=int64_t(i+p.jump+5)+displacement;
                if (dest<0 || uint64_t(dest)>s.size || p.targetSize>s.size-size_t(dest)) continue;
                if (std::memcmp(s.bytes+dest,p.target,p.targetSize)) continue;
                // A second validated target is not a license to guess.
                if (found.status!=CpuDivStatus::NotFound)
                    return {CpuDivStatus::Ambiguous, nullptr, 0, 0};
                found={byte==expected?CpuDivStatus::NeedsFix:CpuDivStatus::AlreadyFixed,
                       s.bytes+i+p.opcode,expected,replacement};
            }
        }
    }
    return found;
}
inline constexpr uint32_t DecodeAddressableCoreIds(uint32_t cpuidEax) {
    return (cpuidEax >> 26) + 1;
}
}
