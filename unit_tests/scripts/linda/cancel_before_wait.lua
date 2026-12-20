local lanes = require "lanes".configure{ nb_user_keepers = 1 }

-- ##################################################################################################
-- linda:cancel() must wake a lane that is inside a blocking operation of this linda, after the operation tested the
-- status of the linda and before it starts to wait. The notification used to be lost: linda:cancel() changed the
-- status and notified without the keeper mutex, so the lane waited forever (or until the wake period of the linda,
-- which is off by default) although the linda was cancelled.
-- The window is the keeper call of the operation. Its length depends on what the operation carries, so each case runs
-- with several sizes; the lane tells that it is about to block through a linda of another keeper, so that the main state
-- never waits for the keeper the lane is using.
-- ##################################################################################################

local blocker = lanes.linda{ name = "blocker", group = 0 }
local signal = lanes.linda{ name = "signal", group = 1 }

local SIZES = { 1, 10, 100, 300, 1000, 3000 }
local ROUNDS = 10

-- runs gen_(blocker, signal, size) ROUNDS times per size, cancels the linda when the lane says "ready", returns the number of lanes that were not woken
local function count_lost(gen_, who_)
    local _lost = 0
    for _, _size in ipairs(SIZES) do
        for _ = 1, ROUNDS do
            local _h = gen_(blocker, signal, _size)
            assert(signal:receive(10, "ready"), "the lane did not start")
            blocker:cancel(who_)
            _h:join(2)
            if _h.status ~= "done" then
                assert(_h.status == "waiting", _h.status)
                _lost = _lost + 1
                -- the lane waits now: a second call wakes it, so that the test can end
                blocker:cancel(who_)
                _h:join(10)
                assert(_h.status == "done", _h.status)
            end
            -- the operation returned nil, lanes.cancel_error
            assert(_h[1] == nil and _h[2] == lanes.cancel_error)
            blocker:cancel("none")
            assert(blocker.status == "active")
        end
    end
    return _lost
end

-- linda:receive() on many slots: the keeper looks at all of them before the lane waits
do
    local _gen = lanes.gen("*", function(blocker_, signal_, size_)
        local _slots = {}
        for _i = 1, size_ do
            _slots[_i] = "slot" .. _i -- not a number: a number in front is the timeout
        end
        signal_:send("ready", true)
        return blocker_:receive(table.unpack(_slots))
    end)
    local _lost = count_lost(_gen, "read")
    assert(_lost == 0, _lost .. " lanes in linda:receive() were not woken by linda:cancel('read')")
    _lost = count_lost(_gen, "both")
    assert(_lost == 0, _lost .. " lanes in linda:receive() were not woken by linda:cancel('both')")
end

-- linda:send() of a big table to a full slot: the table is copied to the keeper before the lane waits
do
    blocker:limit("full", 1)
    assert(blocker:send("full", true))
    local _gen = lanes.gen("*", function(blocker_, signal_, size_)
        local _data = {}
        for _i = 1, size_ do
            _data[_i] = _i
        end
        signal_:send("ready", true)
        return blocker_:send("full", _data)
    end)
    local _lost = count_lost(_gen, "write")
    assert(_lost == 0, _lost .. " lanes in linda:send() were not woken by linda:cancel('write')")
    assert(blocker:count("full") == 1)
end
