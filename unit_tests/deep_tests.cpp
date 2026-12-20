#include "_pch.hpp"
#include "shared.h"

// yeah it's dirty, I will do better someday
#include "../deep_userdata_example/deep_userdata_example.cpp"


// #################################################################################################
// #################################################################################################

TEST_CASE("misc.deep_userdata.example")
{
    LuaState S{ LuaState::WithBaseLibs{ true }, LuaState::WithFixture{ true } };
    S.requireSuccess(
        " lanes = require 'lanes'.configure()"
        " fixture = require 'fixture'"
        " due = require 'deep_userdata_example'"
    );

    SECTION("garbage collection collects")
    {
        S.requireSuccess("assert(true)");
        S.requireFailure("assert(false)");
        if constexpr (LUA_VERSION_NUM >= 503) { // Lua < 5.3 only supports a table uservalue
            S.requireSuccess(
                // create a deep userdata object without referencing it. First uservalue is a function, and should be called on __gc
                " due.new_deep(1):setuv(1, function() collected = collected and collected + 1 or 1 end)"
                " due.new_deep(1):setuv(1, function() collected = collected and collected + 1 or 1 end)"
                " collectgarbage()"                         // and collect it
                " assert(collected == 2)"
            );
        }
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("reference counting")
    {
        S.requireSuccess(
            " d = due.new_deep(1)"                         // create a deep userdata object
            " d:set(42)"                                   // set some value
            " assert(d:refcount() == 1)"
        );
        S.requireSuccess(
            " l = lanes.linda()"
            " b, s = l:set('k', d, d)"                     // store it twice in the linda
            " assert(b == false and s == 'under')"         // no waking, under capacity
            " assert(d:refcount() == 2)"                   // 1 ref here, 1 in the keeper (even if we sent it twice)
        );
        S.requireSuccess(
            " n, d = l:get('k')"                           // pull it out of the linda
            " assert(n == 1 and type(d) == 'userdata')"    // got 1 item out of the linda
            " assert(d:get() == 42 and d:refcount() == 2)" // 1 ref here, 1 in the keeper (even if we sent it twice)
        );
        S.requireSuccess(
            " l = nil"
            " collectgarbage()"                            // clears the linda, removes its storage from the keeper
            " lanes.collectgarbage()"                      // collect garbage inside the keepers too, to finish cleanup
            " assert(d:refcount() == 1)"                   // 1 ref here
        );
        if constexpr (LUA_VERSION_NUM >= 503) { // Lua < 5.3 only supports a table uservalue
            S.requireSuccess(
                " d:setuv(1, function() collected = collected and collected + 1 or 1 end)"
                " d = nil"                                 // clear last reference
                " collectgarbage()"                        // force collection
                " assert(collected == 1)"                  // we should see it
            );
        }
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("collection from inside a Linda")
    {
        S.requireSuccess(
            " d = due.new_deep(1)"                         // create a deep userdata object
            " d:set(42)"                                   // set some value
            " assert(d:refcount() == 1)"
        );
        S.requireSuccess(
            " l = lanes.linda()"
            " b, s = l:set('k', d, d)"                     // store it twice in the linda
            " assert(b == false and s == 'under')"         // no waking, under capacity
            " assert(d:refcount() == 2)"                   // 1 ref here, 1 in the keeper (even if we sent it twice)
        );
        S.requireSuccess(
            " d = nil"
            " collectgarbage()"                            // force collection
            " l = nil"
            " collectgarbage()"                            // clears the linda, removes its storage from the keeper
            " lanes.collectgarbage()"                      // collect garbage inside the keepers too, to finish cleanup
            " assert(due.get_deep_count() == 0)"
        );
    }
}

// #################################################################################################
// #################################################################################################

// linda:receive() releases the keeper copy of a clonable userdata right away, it doesn't wait for the keeper GC
// (keepers_gc_threshold = -1 by default: the keeper GC never runs during these tests)
TEST_CASE("misc.clonable_userdata.receive_releases_keeper_copy")
{
    LuaState S{ LuaState::WithBaseLibs{ true }, LuaState::WithFixture{ true } };
    S.requireSuccess(
        " lanes = require 'lanes'.configure()"
        " due = lanes.require 'deep_userdata_example'"
        " l = lanes.linda()"
        " fullgc = function() collectgarbage() collectgarbage() end"
        " fullgc()"
        " c0 = due.get_clonable_count()"
        " live = function() fullgc() return due.get_clonable_count() - c0 end"
    );

    SECTION("plain values")
    {
        S.requireSuccess(
            " for i = 1, 100 do"
            "     local c = due.new_clonable() c:set(i)"
            "     l:send('k', c)"
            "     local k, r = l:receive('k')"
            "     assert(k == 'k' and r:get() == i)"
            " end"
            " assert(live() == 0, 'live: ' .. live())"
        );
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("values nested in tables")
    {
        S.requireSuccess(
            " for i = 1, 100 do"
            "     local a, b = due.new_clonable(), due.new_clonable() a:set(i) b:set(-i)"
            "     l:send('k', {data = a, t = i, more = {deeper = {b}}, [a] = 'key'})"
            "     local k, r = l:receive('k')"
            "     assert(r.data:get() == i and r.more.deeper[1]:get() == -i and r[r.data] == 'key')"
            " end"
            " assert(live() == 0, 'live: ' .. live())"
        );
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("receive_batched")
    {
        S.requireSuccess(
            " for i = 1, 30 do"
            "     local c = due.new_clonable() c:set(i)"
            "     l:send('k', c)"
            " end"
            " assert(live() == 30)"                     // the keeper copies, the originals are collected
            " for i = 1, 10 do"
            "     local k, x, y, z = l:receive_batched('k', 3)"
            "     assert(x:get() == 3 * i - 2 and y:get() == 3 * i - 1 and z:get() == 3 * i)"
            " end"
            " assert(live() == 0, 'live: ' .. live())"
        );
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("same userdata twice in one value")
    {
        S.requireSuccess(
            " local c = due.new_clonable() c:set(42)"
            " l:send('k', {c, c})"
            " c = nil"
            " local k, r = l:receive('k')"
            " assert(r[1] == r[2] and r[1]:get() == 42)"
            " r = nil"
            " assert(live() == 0, 'live: ' .. live())"
        );
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("same userdata sent twice in one call is not released early")
    {
        S.requireSuccess(
            " local c = due.new_clonable() c:set(42)"
            " l:send('k', c, c)"                        // a single keeper copy, referenced twice
            " c = nil"
            " local k, r1 = l:receive('k')"
            " assert(r1:get() == 42)"
            " local k, r2 = l:receive('k')"
            " assert(r2:get() == 42)"                   // -1 if the keeper copy was finalized by the first receive
            " r1, r2 = nil, nil"
            " lanes.collectgarbage()"                   // the keeper GC must release this one
            " assert(live() == 0, 'live: ' .. live())"
        );
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("linda:get does not release")
    {
        S.requireSuccess(
            " local c = due.new_clonable() c:set(42)"
            " l:set('k', c)"
            " c = nil"
            " for i = 1, 3 do"
            "     local n, r = l:get('k')"
            "     assert(n == 1 and r:get() == 42)"
            " end"
            " assert(live() == 1, 'live: ' .. live())" // the keeper copy is still in the slot (and referenced by it)
            " local k, r = l:receive('k')"              // receive is allowed on a slot written by set
            " assert(r:get() == 42)"
            " r = nil"
            " assert(live() == 0, 'live: ' .. live())"
        );
    }

    // ---------------------------------------------------------------------------------------------

    // the keeper copy must still have its metatable when its __gc is called
    SECTION("__gc that checks its argument with luaL_checkudata")
    {
        S.requireSuccess(
            " for i = 1, 100 do"
            "     local c = due.new_checked_clonable() c:set(i)"
            "     l:send('k', c)"
            "     local k, r = l:receive('k')"
            "     assert(k == 'k' and r:get() == i)"
            " end"
            " assert(live() == 0, 'live: ' .. live())"
            " for i = 1, 30 do"
            "     local c = due.new_checked_clonable() c:set(i)"
            "     l:send('k', {c})"
            " end"
            " assert(live() == 30, 'live: ' .. live())" // the keeper copies, the originals are collected
            " for i = 1, 10 do"
            "     local k, x, y, z = l:receive_batched('k', 3)"
            "     assert(x[1]:get() == 3 * i - 2 and y[1]:get() == 3 * i - 1 and z[1]:get() == 3 * i)"
            " end"
            " assert(live() == 0, 'live: ' .. live())"
        );
    }

    // ---------------------------------------------------------------------------------------------

    SECTION("__gc that raises an error is called exactly once")
    {
        S.requireSuccess(
            " local c = due.new_checked_clonable() c:set(666)" // with this value __gc releases the object, then raises
            " l:send('k', c)"
            " c:set(0)"
            " c = nil"
            " assert(live() == 1, 'live: ' .. live())"  // the keeper copy
            " local k, r = l:receive('k')"              // the error of the keeper copy's __gc is swallowed
            " assert(r:get() == 666)"
            " r:set(0)"
            " r = nil"
            " assert(live() == 0, 'live: ' .. live())"
            " lanes.collectgarbage()"                   // the keeper GC must not finalize the keeper copy a second time
            " assert(live() == 0, 'live: ' .. live())"  // -1 if it did
        );
    }
}

#define MAKE_TEST_CASE(DIR, FILE, CONDITION) \
    TEST_CASE("scripted_tests." #DIR "." #FILE) \
    { \
        FileRunner _runner(R"(.\unit_tests\scripts)"); \
        _runner.performTest(FileRunnerParam{ #DIR "/" #FILE, TestType::CONDITION }); \
    }

MAKE_TEST_CASE(misc, deeptest, AssertNoLuaError)
