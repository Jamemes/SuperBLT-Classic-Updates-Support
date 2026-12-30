#pragma once
#include <array>
#include <cstddef>
#include <cstdint>
#include <vector>

namespace diesel2 {
enum class Profile { Unknown, Lua51Cdecl, Lua51Fastcall, LuaJitCdecl };
struct ExecSection { const uint8_t* bytes; size_t size; };
struct Signature { const char* bytes; const char* mask; size_t size; };
struct Candidate { Profile profile; std::array<Signature,4> signatures; };

// Verified anchor signatures from steam-test1/early-pd2-superblt,
// the 2016 BLT post-Crimefest compatibility source, and the final x86 SuperBLT source.
// Never select a profile on one partial match or a game.ver string.
inline constexpr Candidate candidates[] = {
  {Profile::Lua51Cdecl, {{
    {"\x8b\x44\x24\x08\x56\x8b\x74\x24\x08\x8b\x56\x08", "xxxxxxxxxxxx", 12},
    {"\x8b\x4c\x24\x10\x83\xec\x08\x56\x8b\x74\x24\x10", "xxxxxxxxxxxx", 12},
    {"\x8b\x44\x24\x0c\x56\x8b\xf1\x85", "xxxxxxxx", 8},
    {"\x8b\x44\x24\x08\x56\x50\x8b\xf1\x8b", "xxxxxxxxx", 9},
  }}},
  {Profile::Lua51Fastcall, {{
    {"\x55\x8b\xec\x83\xe4\xf8\x56\x8b\xf1\xb9\x00\x00\x00\x00\x66\xff\x46\x34", "xxxxxxxxxx????xxxx", 18},
    {"\x55\x8b\xec\x83\xe4\xf8\x83\xec\x08\x56\x8b\xf2", "xxxxxxxxxxxx", 12},
    {"\x51\x8b\x44\x24\x10\x53\x56\x57\x8b\xf9\x85\xc0", "xxxxxxxxxxxx", 12},
    {"\x56\xff\x74\x24\x0c\x8b\xf1\xba\x00\x00\x00\x00\x8b\x0e", "xxxxxxxx????xx", 14},
  }}},
  {Profile::LuaJitCdecl, {{
    {"\x8b\x44\x24\x08\x8b\x54\x24\x04\xff\x44\x24\x0c\x8d\x0c\xc5\x00", "xxxxxxxxxxxxxxxx", 16},
    {"\x8b\x54\x24\x04\x8b\x4c\x24\x10\x53\x56\x8b\x72\x08\x8a", "xxxxxxxxxxxxxx", 14},
    {"\x55\x8b\xec\x8b\x45\x10\x56\x8b\xf1\x85\xc0\x75\x08\x50\x68", "xxxxxxxxxxxxxxx", 15},
    {"\x55\x8b\xec\x6a\x00\x68\x00\x00\x00\x00\x64\xa1\x00\x00\x00\x00\x50\x81\xec\x00\x00\x00\x00\xa1\x00\x00\x00\x00\x33\xc5\x89\x45\x00\x53\x56\x57\x50\x8d\x45\x00\x64\xa3\x00\x00\x00\x00\x8b\xd9\xa1\x00\x00\x00\x00\xa8", "xxxx?x????xx????xxx????x????xxxx?xxxxxx?xx????xxx????x", 54},
  }}},
};
inline bool Unique(const std::vector<ExecSection>& sections, const Signature& sig) {
    unsigned matches = 0;
    for (const auto& section : sections) {
        if (!section.bytes || section.size < sig.size) continue;
        for (size_t i = 0; i <= section.size - sig.size; ++i) {
            size_t j = 0;
            for (; j < sig.size; ++j) {
                if (sig.mask[j] != '?' &&
                    section.bytes[i+j] != static_cast<uint8_t>(sig.bytes[j])) break;
            }
            if (j == sig.size && ++matches > 1) return false;
        }
    }
    return matches == 1;
}
inline Profile DetectProfile(const std::vector<ExecSection>& sections) {
    Profile result = Profile::Unknown;
    for (const auto& c : candidates) {
        bool match = true;
        for (const auto& s : c.signatures) {
            if (!Unique(sections, s)) { match = false; break; }
        }
        if (!match) continue;
        if (result != Profile::Unknown) return Profile::Unknown;
        result = c.profile;
    }
    return result;
}
}
