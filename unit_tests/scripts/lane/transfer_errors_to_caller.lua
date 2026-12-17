local lanes = require "lanes".configure()

-- ##################################################################################################
-- A lane hands its caller a value that cannot be transferred: the caller must get a Lua error.
-- These transfers copy from the lane's state, where no protected call is running anymore, so an error raised there by
-- the transfer used to abort the whole process.
-- ##################################################################################################

local function check_fails(what_, f_, expected_)
    local _ok, _err = pcall(f_)
    assert(not _ok, what_ .. ": should have failed")
    assert(type(_err) == "string" and string.find(_err, expected_, 1, true), what_ .. ": unexpected error '" .. tostring(_err) .. "'")
end

-- a C closure that no state knows by name, read with h[1] and with h:join()
local gmatch_gen = lanes.gen("*", function() return string.gmatch("a", "a") end)
check_fails("h[1] of a C closure", function() return gmatch_gen()[1] end, "not found in")
check_fails("h:join() of a C closure", function() return gmatch_gen():join() end, "not found in")

-- a full userdata that is neither deep nor clonable nor registered (a file handle, this script opened for reading), as a result
-- and as the error value
local this_script = debug.getinfo(1, "S").source:sub(2)
check_fails("h[1] of a file", function() return lanes.gen("*", function(p_) return assert(io.open(p_, "r")) end)(this_script)[1] end, "not found in")
check_fails("h:join() of an error file", function() return lanes.gen("*", function(p_) error(assert(io.open(p_, "r"))) end)(this_script):join() end, "not found in")

-- a C function the lane knows by name, but its caller does not (the module is only loaded in the lane)
check_fails("h[1] of a function unknown to the caller",
    function() return lanes.gen("*", { required = { "deep_userdata_example" } }, function() return require("deep_userdata_example").new_deep end)()[1] end,
    "not found in"
)

-- a coroutine lane that yields such a value
check_fails("h:resume() of a C closure",
    function() return lanes.coro("*", function() coroutine.yield(string.gmatch("a", "a")) end)():resume() end,
    "Failed to retrieve yielded values"
)

-- a module of 'required' whose loading fails with an error object that cannot be transferred
check_fails("required module with a file as error",
    function() return lanes.gen("*", { required = { "lane._require_error_object" } }, function() return 1 end)() end,
    "cannot transfer the error raised by require 'lane._require_error_object'"
)

-- control: values that can be transferred still are, and a value of an unsupported type still gives the old error
local ok, a, b, c = lanes.gen("*", function() return 1, "two", { 3 } end)():join()
assert(ok == true and a == 1 and b == "two" and c[1] == 3)
check_fails("h[1] of a coroutine", function() return lanes.gen("*", function() return coroutine.create(print) end)()[1] end, "Tried to copy unsupported types")
