local lanes = require "lanes".configure{ nb_user_keepers = 1 }

-- ##################################################################################################
-- A cancel request that arrives while a lane is inside a blocking linda operation, after the operation tested the
-- request and before it starts to wait, must wake the lane. It used to be lost: Lane::cancel() notified a lane only if
-- its status was already "waiting", and without the lock the lane waits with, so the lane waited forever (or until the
-- wake period of the linda, which is off by default) and cancel() returned false, "timeout".
-- The window is the keeper call of the operation. Its length depends on what the operation carries, so each case runs
-- with several sizes; the lane tells that it is about to block through a linda of another keeper, so that the main state
-- never waits for the keeper the lane is using.
-- ##################################################################################################

local blocker = lanes.linda{ name = "blocker", group = 0 }
local signal = lanes.linda{ name = "signal", group = 1 }

local SIZES = { 1, 10, 100, 300, 1000, 3000 }
local ROUNDS = 10

-- runs gen_(blocker, signal, size) ROUNDS times per size, cancels each lane when it says "ready", returns the number of lost cancels
local function count_lost(gen_, mode_)
    local _lost = 0
    for _, _size in ipairs(SIZES) do
        for _ = 1, ROUNDS do
            local _h = gen_(blocker, signal, _size)
            assert(signal:receive(10, "ready"), "the lane did not start")
            local _ok, _err = _h:cancel(mode_, 2, true) -- timeout 2 s, wake the lane (not the default for "soft")
            if not _ok then
                assert(_err == "timeout")
                _lost = _lost + 1
                -- the lane waits now: a second request wakes it, so that the test can end
                assert(_h:cancel(mode_, 10, true))
            end
            assert(_h.status == ((mode_ == "hard") and "cancelled" or "done"), _h.status)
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
    local _lost = count_lost(_gen, "hard")
    assert(_lost == 0, _lost .. " hard cancels of a lane in linda:receive() were lost")
    _lost = count_lost(_gen, "soft")
    assert(_lost == 0, _lost .. " soft cancels of a lane in linda:receive() were lost")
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
    local _lost = count_lost(_gen, "hard")
    assert(_lost == 0, _lost .. " hard cancels of a lane in linda:send() were lost")
    assert(blocker:count("full") == 1)
end
