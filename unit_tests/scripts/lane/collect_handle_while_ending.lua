local lanes = require "lanes".configure{ track_lanes = true }

-- ##################################################################################################
-- The handle of a lane is collected while the lane thread ends: the lane must still be cleaned up (no longer tracked).
-- lane_gc() and the end of the lane thread used to race: if the handle was collected after the thread had looked at the
-- selfdestruct chain and before it stored its final status, nobody ever closed the lane, and lanes could not shut down cleanly.
-- ##################################################################################################

local function count_tracked(name_)
    local _n = 0
    for _, _t in ipairs(lanes.threads() or {}) do
        if _t.name == name_ then
            _n = _n + 1
        end
    end
    return _n
end

local function wait_until_untracked(name_)
    -- every lane thread has ended long before; give the cleanup a moment
    for _ = 1, 50 do
        collectgarbage()
        if count_tracked(name_) == 0 then
            return 0
        end
        lanes.sleep(0.02)
    end
    return count_tracked(name_)
end

-- a failed lane creation (a coroutine cannot be copied): the handle is garbage from the start (wide race window)
do
    local _gen = lanes.gen("*", { name = "failed_creation" }, function() end)
    local _co = coroutine.create(print)
    for _ = 1, 20 do
        assert(not pcall(_gen, _co), "lane creation should have failed")
        collectgarbage() -- collects the handle of the failed lane
    end
    local _left = wait_until_untracked("failed_creation")
    assert(_left == 0, _left .. " failed lane creations were never cleaned up")
end

-- fire-and-forget lanes that run normally, the handle is collected at varying moments around the end of the lane
do
    local _gen = lanes.gen("*", { name = "fire_and_forget" }, function() return 1 end)
    for _i = 1, 1000 do
        _gen()
        local _x = 0
        for _j = 1, ((_i * 7919) % 400) * 25 do
            _x = _x + _j
        end
        collectgarbage()
    end
    local _left = wait_until_untracked("fire_and_forget")
    assert(_left == 0, _left .. " fire-and-forget lanes were never cleaned up")
end
