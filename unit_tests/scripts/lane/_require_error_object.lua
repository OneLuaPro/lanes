-- used by lane/transfer_errors_to_caller.lua: a module whose loading fails with an error object lanes cannot transfer
-- (a file handle: a full userdata that is neither deep nor clonable nor registered; this module file itself is opened)
error(assert(io.open(debug.getinfo(1, "S").source:sub(2), "r")))
