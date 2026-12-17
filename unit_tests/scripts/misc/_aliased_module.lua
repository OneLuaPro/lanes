-- used by misc/lookup_names.lua: one C function exported under two names, 'zz' is shorter, 'aaa' sorts first
local f = coroutine.wrap(function() end)
return { zz = f, aaa = f }
