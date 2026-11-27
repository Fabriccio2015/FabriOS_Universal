local args = { ... }
loadfile("/fabrios/system/lua.lua","bt",_ENV)(table.unpack(args))
