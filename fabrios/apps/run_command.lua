local args = { ... }
local args_comando = {table.unpack(args)}
table.remove(args_comando, 1)
local programa, error = loadfile(args[1],"bt",_ENV)
if programa then
    local exito, error = pcall(programa, table.unpack(args_comando))
    if not exito then
        print("ERROR: " .. error)
    end
else
    print("ERROR: " .. error)
end
