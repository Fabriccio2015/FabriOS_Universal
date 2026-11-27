local args = { ... }
if #args < 2 then
    error("Especifique los 2 argumentos")
end
local origen = "/" .. shell.resolve(args[1])
local destino = "/" .. shell.resolve(args[2])
if not fs.exists(origen) then
    error("El archivo o directorio que quiere copiar no existe")
end
fs.copy(origen, destino)
