-- ##################################################################################################
-- lanes transfers C functions by name: every state must find the same name for them.
-- ##################################################################################################

-- 1. A module that sets no global and was loaded before lanes.configure(): the scan of lanes.configure() names its contents
-- 'package/loaded/<module>/...'. Registering it afterwards with lanes.require() (or lanes.register()) must give them the names
-- a lane that requires the module uses. This used to be ignored: the earlier scan had marked the module tables as visited.
local before = require "misc._module_without_global"
local lanes = require "lanes".configure()
lanes.require "misc._module_without_global"
local function in_lane(f_, path_)
    return lanes.gen("*", { required = { "misc._module_without_global" } },
        function(fn_, p_)
            local _m = require "misc._module_without_global"
            local _f = (p_ == "sub") and _m.sub.f or _m.f
            return fn_ == _f, _f
        end
    )(f_, path_)
end
for _, _path in ipairs{ "top", "sub" } do
    local _f = (_path == "sub") and before.sub.f or before.f
    local _ok, _same, _back = pcall(function() local _h = in_lane(_f, _path) return _h[1], _h[2] end)
    assert(_ok, "transfer of the " .. _path .. " function failed: " .. tostring(_same))
    assert(_same == true, _path .. " function: the lane got another function")
    assert(_back == _f, _path .. " function: the transfer back to the caller gave another function")
end

-- 2. One C function exported under two names: every state must keep the same one, whatever order its table walk yields
-- (the order is randomized per state). The comparison used to keep the shorter name or the one that sorts first, which is
-- not an order, so the kept name depended on the walk order.
local alias = lanes.require "misc._aliased_module"
local gen = lanes.gen("*", { required = { "misc._aliased_module" } }, function(fn_) return fn_ == require("misc._aliased_module").zz end)
for _i = 1, 40 do
    local _ok, _res = pcall(function() return gen(alias.zz)[1] end)
    assert(_ok and _res == true, "lane #" .. _i .. ": transfer of the aliased function failed: " .. tostring(_res))
end
