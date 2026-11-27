if fs.exists("/fabrios/autoexec.lua") then
    loadfile("/fabrios/autoexec.lua","t",_ENV)()
end
local shell = "/fabrios/apps/lua.lua"
if fs.exists("/fabrios/system/config/shell.txt") then
    local archivo = fs.open("/fabrios/system/config/shell.txt","r")
    shell = archivo.readAll()
    archivo.close()
end
loadfile(shell,"bt",_ENV)()
