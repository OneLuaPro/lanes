local lanes = require "lanes".configure()

-- ##################################################################################################
-- Lanes whose handle was collected while they run are still running when the script ends. At shutdown, the Universe cancels
-- them and waits until they have cleaned up after themselves. A lane used to signal the end of its cleanup before it deleted
-- itself, and the deletion still uses the Universe (lane tracker, allocator), which the shutdown may already have freed.
-- This script passes either way; the use after free shows only in a build with AddressSanitizer or ThreadSanitizer.
-- ##################################################################################################

local gen = lanes.gen("*", { name = "busy" }, function()
    local _t = os.clock()
    while os.clock() - _t < 0.05 do end
    return 1
end)
for _ = 1, 4 do
    gen()
end
collectgarbage() -- the handles are collected while the lanes run: the lanes clean up after themselves
