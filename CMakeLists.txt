cmake_minimum_required(VERSION 3.20)
project(IEX VERSION 0.4.1 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Portable core: Lua glue, EEex-compatible API, logging. No OS headers here.
set(IEX_CORE_SOURCES
    src/core/log.cpp
    src/core/iex_core.cpp
    src/core/callsite_hook.cpp
    src/core/engine_types.cpp
    src/core/lua_objects.cpp
    src/core/lua_methods.cpp
    src/core/events.cpp
    src/core/event_hooks.cpp
    src/core/lua_engine.cpp
    src/core/effects.cpp
    src/core/lua_net.cpp
    src/core/lua_memory.cpp
    src/core/actionbar.cpp
    src/core/lua_resources.cpp
    src/core/framerate.cpp
    src/core/spell_slots.cpp
    src/core/spell_lists.cpp
    src/core/kit_limit.cpp
    src/core/caster_level.cpp
    src/core/xp_cap.cpp
    src/core/summon_limit.cpp
    src/core/game_over.cpp
    src/core/use_any_item.cpp
    src/core/spell_levels.cpp
    src/core/multiclass.cpp
    src/core/multiclass_rules.cpp
    src/core/multiclass_sprite.cpp
    src/core/multiclass_kits.cpp
    src/core/multiclass_sites.cpp
    src/core/multiclass_splprot.cpp
    src/core/career.cpp
    src/core/free_kits.cpp
    src/core/free_dual.cpp
    src/core/multiclass_tables.cpp
    src/core/hd_tiles.cpp
    src/core/hd_mips.cpp
    src/core/engine_fix_triggers.cpp
    src/core/engine_fixes.cpp
    src/core/startup_movies.cpp
    src/core/opcodes.cpp
    src/core/flying_render.cpp
    src/core/opcode_apply.cpp
    src/core/eeex_opcodes.cpp
    src/core/lua_ui.cpp
    src/core/lua_scripting.cpp
    src/core/lua_sprite_hooks.cpp
    src/core/damage_listener.cpp
    src/core/projectile_mutators.cpp
    src/core/op214_lua.cpp
    src/core/modules.cpp
    src/core/ui_scale.cpp
    src/core/invis_targets.cpp
    src/core/vision.cpp
    src/core/object_ids.cpp
    src/core/native_hooks.cpp
    src/core/native_hooks_sado.cpp
    src/core/item_usable.cpp
    src/core/morpheus_fixpack.cpp
    src/core/sa_feats.cpp
    src/core/sa_skills.cpp
    src/core/pathfinding.cpp
    src/core/settings.cpp
    src/core/lua_ini.cpp
    src/core/marshal.cpp
    src/core/reg_hook.cpp
    src/core/native_stick.cpp
    src/core/dice.cpp
    src/core/casting.cpp
    src/core/metamagic.cpp
    src/core/haste_level.cpp
    src/core/hook_points.cpp
    src/core/game_files.cpp
)

if(WIN32)
    enable_language(ASM_MASM)
    # IEX.dll: injected into Baldur.exe by IEXLauncher.exe (DllMain runs after all static initializers).
    add_library(iex_core STATIC ${IEX_CORE_SOURCES})
    target_include_directories(iex_core PUBLIC src/core)
        add_library(IEX SHARED src/platform/win64/dll/dllmain.cpp src/platform/win64/dll/memory_win64.cpp
        src/platform/win64/dll/net_win64.cpp src/platform/win64/dll/reg_thunk_win64.asm)
    target_link_libraries(IEX PRIVATE iex_core ws2_32)

    # IEXLauncher.exe: starts the game suspended and loads IEX.dll before the game's entry point runs.
    add_executable(IEXLauncher src/platform/win64/launcher/main.cpp)
    # No console window; keep wmain as the entry point.
    target_link_options(IEXLauncher PRIVATE /SUBSYSTEM:WINDOWS /ENTRY:wmainCRTStartup)
elseif(UNIX AND NOT APPLE)
    enable_language(ASM)
    # libiex.so: loaded through LD_PRELOAD. Its entry is a constructor in preload.cpp; .init_array entries run in
    # link order, so preload.cpp is linked LAST: every core global is constructed before IEX starts.
    add_library(iex SHARED ${IEX_CORE_SOURCES} src/platform/linux64/memory_linux64.cpp
        src/platform/linux64/net_linux64.cpp src/platform/linux64/reg_thunk_linux64.S
        src/platform/linux64/preload.cpp)
    target_include_directories(iex PRIVATE src/core)
    target_link_libraries(iex PRIVATE dl)
endif()


# Host tests (no game needed): cmake -DIEX_BUILD_TESTS=ON, then ctest.
option(IEX_BUILD_TESTS "Build the host tests" OFF)
if(IEX_BUILD_TESTS)
    enable_testing()
    add_executable(crit_rules_test tools/crittest/crit_rules_test.cpp)
    target_include_directories(crit_rules_test PRIVATE src/core)
    add_test(NAME crit_rules COMMAND crit_rules_test)
    add_executable(dice_rules_test tools/dicetest/dice_rules_test.cpp)
    target_include_directories(dice_rules_test PRIVATE src/core)
    add_test(NAME dice_rules COMMAND dice_rules_test)
    add_executable(casting_rules_test tools/castingtest/casting_rules_test.cpp)
    target_include_directories(casting_rules_test PRIVATE src/core)
    add_test(NAME casting_rules COMMAND casting_rules_test)
    add_executable(damage_dice_rules_test tools/dicetest/damage_dice_rules_test.cpp)
    target_include_directories(damage_dice_rules_test PRIVATE src/core)
    add_test(NAME damage_dice_rules COMMAND damage_dice_rules_test)
    add_executable(haste_rules_test tools/hastetest/haste_rules_test.cpp)
    target_include_directories(haste_rules_test PRIVATE src/core)
    add_test(NAME haste_rules COMMAND haste_rules_test)
    add_executable(xp_cap_rules_test tools/xpcaptest/xp_cap_rules_test.cpp)
    target_include_directories(xp_cap_rules_test PRIVATE src/core)
    add_test(NAME xp_cap_rules COMMAND xp_cap_rules_test)
    add_executable(op406_rules_test tools/op406test/rules_test.cpp)
    target_include_directories(op406_rules_test PRIVATE src/core)
    add_test(NAME op406_rules COMMAND op406_rules_test)
    add_executable(summon_rules_test tools/summontest/summon_rules_test.cpp)
    target_include_directories(summon_rules_test PRIVATE src/core)
    add_test(NAME summon_rules COMMAND summon_rules_test)
    add_executable(game_over_rules_test tools/gameovertest/game_over_rules_test.cpp)
    target_include_directories(game_over_rules_test PRIVATE src/core)
    add_test(NAME game_over_rules COMMAND game_over_rules_test)
    add_executable(use_any_rules_test tools/useanytest/use_any_rules_test.cpp)
    target_include_directories(use_any_rules_test PRIVATE src/core)
    add_test(NAME use_any_rules COMMAND use_any_rules_test)
    add_executable(spell_levels_test tools/spelllevels/unit_test.cpp)
    target_include_directories(spell_levels_test PRIVATE src/core)
    add_test(NAME spell_levels COMMAND spell_levels_test)
    add_executable(modules_rules_test tools/modulestest/modules_rules_test.cpp)
    target_include_directories(modules_rules_test PRIVATE src/core)
    add_test(NAME modules_rules COMMAND modules_rules_test)
    add_executable(game_files_test tools/gamefilestest/game_files_test.cpp src/core/game_files.cpp)
    target_include_directories(game_files_test PRIVATE src/core)
    add_test(NAME game_files COMMAND game_files_test)
    add_executable(bit_ops_test tools/bittest/bit_ops_test.cpp)
    target_include_directories(bit_ops_test PRIVATE src/core)
    add_test(NAME bit_ops COMMAND bit_ops_test)
    add_executable(multiclass_test tools/multiclass/unit_test.cpp)
    target_include_directories(multiclass_test PRIVATE src/core)
    add_test(NAME multiclass COMMAND multiclass_test ${CMAKE_CURRENT_SOURCE_DIR}/weidu/IEX/multiclass/iexmulti.2da)
    # The game embeds Lua 5.2: the Lua host tests need 5.2+ (loadfile with an env, table.pack). A plain `lua` that is
    # 5.1 / LuaJIT fails them (op214_lua: "IEX_GetListeners nil"), so the versioned 5.2+ binaries come first.
    find_program(IEX_LUA_EXE NAMES lua5.4 lua5.3 lua5.2 lua)
    if(IEX_LUA_EXE)
        add_test(NAME item_charges COMMAND ${IEX_LUA_EXE} tools/itemtest/test_items.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME missing_api COMMAND ${IEX_LUA_EXE} tools/missingtest/test_missing.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME damage_listener COMMAND ${IEX_LUA_EXE} tools/damagetest/test_damage.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME module_popups COMMAND ${IEX_LUA_EXE} tools/popuptest/test_popups.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME module_attack_info COMMAND ${IEX_LUA_EXE} tools/attackinfotest/test_attack_info.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME modules_scale_hotkey_invis COMMAND ${IEX_LUA_EXE} tools/modulestest/test_modules.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME eeex_matchobject COMMAND ${IEX_LUA_EXE} tools/matchobjtest/test_matchobject.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME unknown_object_ids COMMAND ${IEX_LUA_EXE} tools/unknownobjtest/test_unknown_objects.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME sa_cleave_router COMMAND ${IEX_LUA_EXE} tools/safeats/test_cleave_router.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME free_kits COMMAND ${IEX_LUA_EXE} tools/freekits/test_free_kits.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME free_dual COMMAND ${IEX_LUA_EXE} tools/freekits/test_free_dual.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME class_spell_tool COMMAND ${IEX_LUA_EXE} tools/classspelltool/test_classspelltool.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME projectile_mutators COMMAND ${IEX_LUA_EXE} tools/projectile/test_projectile.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME free_rules COMMAND ${IEX_LUA_EXE} tools/freekits/test_free_rules.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME multiclass_ui COMMAND ${IEX_LUA_EXE} tools/multiclass/test_ui.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME op214_lua COMMAND ${IEX_LUA_EXE} tools/op214/test_op214.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME actionbar_custom COMMAND ${IEX_LUA_EXE} tools/actionbar/test_actionbar.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME actionbar_parts COMMAND ${IEX_LUA_EXE} tools/actionbar/test_actionbar_parts.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME actionbar_override COMMAND ${IEX_LUA_EXE} tools/actionbar/test_override.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME options_restart COMMAND ${IEX_LUA_EXE} tools/optionstest/test_options_restart.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME iex15_eeex_parity COMMAND ${IEX_LUA_EXE} tools/iex15test/test_iex15.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
        add_test(NAME cast_warnings COMMAND ${IEX_LUA_EXE} tools/castwarn/test_castwarn.lua
                 WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR})
    endif()
endif()
