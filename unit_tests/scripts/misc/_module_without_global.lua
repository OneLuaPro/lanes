-- used by misc/lookup_names.lua: a module that sets no global, with C functions no other path leads to
-- (coroutine.wrap() returns a new C closure each time)
return { f = coroutine.wrap(function() end), sub = { f = coroutine.wrap(function() end) } }
