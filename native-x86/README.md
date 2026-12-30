# SuperBLT Native x86 — experimental development

Goal: one 32-bit `WSOCK32.dll` for PAYDAY 2 / Diesel 2, from the initial release through Update 246.1. This branch is deliberately separate from the Lua base and its auto-update metadata.

**This is a guarded development baseline, not a universal DLL or a game-verified release.** Do not install on a main game profile. The current patch enables only the recognized LuaJIT cdecl profile after checking that its native signatures resolve uniquely. Early Lua 5.1 cdecl and fastcall are recognized but deliberately leave the game unhooked until their adapters are implemented, except for a narrowly verified startup CPU topology correction where applicable. Unknown/ambiguous signatures fail closed. The proxy continues forwarding the game's Winsock calls. See `native-x86-profile.log` in the game folder.

## Build

On Windows with Visual Studio 2022 C++/Win32 tools, Git, CMake, and Python:
```powershell
./native-x86/build.ps1
```

The same script runs in the branch's GitHub Actions workflow. It obtains upstream commit `2613797e833b983fb5f55b5d6fb075a0518fe55c` and the exact submodule revisions recorded in that commit, applies the reviewed source patch, builds WSOCK32 Release Win32 and checks the PE machine type. Dependency versions are not fetched from moving default branches. Build artifacts remain experimental.

## Compatibility work

- Signature detector: previously classified 36/36 provided desktop EXEs (31 Lua 5.1 cdecl, 3 Lua 5.1 fastcall, 2 LuaJIT cdecl). Unknown and duplicate signatures are rejected. CI runs synthetic detection tests; the original executable files are not committed.
- Existing asset-loader research: resolver and Archive constructor candidates for 36/36 samples; static evidence only.
- Separate 32-bit and 64-bit Archive offset ABI handling (both within x86 game executables).
- TODO: early Lua 5.1 API adapter, fastcall ABI adapter, early DB entry functions, resource-format compatibility and per-generation Wwise/XML hooks. The U153–U236 transition lacks sample coverage.
- TODO: launch and test game fixtures (texture, units/models, XML/Wren, sounds and Lua hooks) on representative builds, then expand the version matrix. A successful CI build is not proof of runtime support.

## Startup divide-by-zero fix

The old engine extracts the six-bit CPUID.04H:EAX[31:26] field with a signed SAR instead of unsigned SHR. With the field saturated at 63, SAR produces -1, then the increment produces zero immediately before an unsigned DIV. Intel documents the count as unsigned-plus-one. U237 and U246.1 already use SHR and a zero guard. The loader now verifies an exact instruction block **and its relative jump to the matching DIV**, refuses ambiguous matches, and changes only the ModR/M byte in memory before any Lua initialization. No EXE on disk is modified. It does not disable E-cores.

The scanner identified 18 affected samples (U70–78 including checked hotfixes, U79, U109.1, U152); other 18 samples are untouched. See `reports/cpu-topology.tsv` (file offsets, not runtime addresses). Tests cover all 64 field values, three compiler layouts, duplicate matches, already-patched sites and corrupt jump targets. Runtime verification on affected Intel hardware is still required; no claim is made about other crash causes or untested updates.

Reference: [Intel Architecture Instruction Set Extensions Programming Reference](https://cdrdv2-public.intel.com/932753/319433-063-architecture-instruction-set-extensions-programming-reference.pdf).

## Sources and licenses

Based on [ZNix SuperBLT](https://gitlab.com/znixian/payday2-superblt) at the pinned commit above and the previous AssetLoader research patch. ABI signatures reference [steam-test1/early-pd2-superblt](https://gitlab.com/steam-test1/early-pd2-superblt) commit `71eae36b4932bbfc8510f14ec2166cfcaf1d7f65` and [JamesWilko/Payday-2-BLT](https://github.com/JamesWilko/Payday-2-BLT) commit `488ae9a`. The GPL-3.0 and original MIT notices are included. Full corresponding source is the pinned upstream plus this branch's patch.
