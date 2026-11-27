-- fsPKG v2
-- Formato de paquetes completamente binario
-- Para CC:Tweaked

local MAGIC = "FSPK"
local VERSION = 1
local CHUNK_SIZE = 8192
local MAX_SAFE_INTEGER = 9007199254740991

local function fail(message)
    error(message, 0)
end

-- =========================================
-- CODIFICACIÓN BINARIA
-- =========================================

local function encodeU16(n)
    return string.char(
        math.floor(n / 256),
        n % 256
    )
end

local function encodeU32(n)
    return string.char(
        math.floor(n / 16777216) % 256,
        math.floor(n / 65536) % 256,
        math.floor(n / 256) % 256,
        n % 256
    )
end

local function encodeU64(n)
    local high = math.floor(n / 4294967296)
    local low = n - high * 4294967296

    return encodeU32(high) .. encodeU32(low)
end

local function decodeU16(s)
    local a, b = s:byte(1, 2)
    return a * 256 + b
end

local function decodeU32(s)
    local a, b, c, d = s:byte(1, 4)

    return ((a * 256 + b) * 256 + c) * 256 + d
end

local function decodeU64(s)
    local high = decodeU32(s:sub(1, 4))
    local low = decodeU32(s:sub(5, 8))

    return high * 4294967296 + low
end

-- =========================================
-- LECTURA Y ESCRITURA
-- =========================================

local function readExact(handle, amount)
    local parts = {}
    local remaining = amount

    while remaining > 0 do
        local data = handle.read(remaining)

        if not data or #data == 0 then
            fail("Archivo fsPKG incompleto")
        end

        parts[#parts + 1] = data
        remaining = remaining - #data
    end

    return table.concat(parts)
end

local function writeFile(handle, path, size)
    local input = fs.open(path, "rb")

    if not input then
        fail("No se pudo leer: " .. path)
    end

    local remaining = size

    while remaining > 0 do
        local amount = math.min(CHUNK_SIZE, remaining)
        local data = input.read(amount)

        if not data or #data == 0 then
            input.close()
            fail("El archivo cambió durante el empaquetado: " .. path)
        end

        handle.write(data)
        remaining = remaining - #data
    end

    if input.read(1) ~= nil then
        input.close()
        fail("El archivo creció durante el empaquetado: " .. path)
    end

    input.close()
end

local function copyFile(handle, path, size)
    local output = fs.open(path, "wb")

    if not output then
        fail("No se pudo crear: " .. path)
    end

    local remaining = size

    while remaining > 0 do
        local amount = math.min(CHUNK_SIZE, remaining)
        local data = readExact(handle, amount)

        output.write(data)
        remaining = remaining - #data
    end

    output.close()
end

-- =========================================
-- RECOPILACIÓN DE ARCHIVOS
-- =========================================

local function collectFiles(path, relative, entries)
    local list = fs.list(path)
    table.sort(list)

    for _, name in ipairs(list) do
        local full = fs.combine(path, name)
        local rel = relative == ""
            and name
            or relative .. "/" .. name

        if fs.isDir(full) then
            entries[#entries + 1] = {
                type = "D",
                path = rel
            }

            collectFiles(full, rel, entries)
        else
            entries[#entries + 1] = {
                type = "F",
                path = rel,
                full = full,
                size = fs.getSize(full)
            }
        end
    end
end

-- =========================================
-- EMPAQUETADO
-- =========================================

local function pack(source, destination)
    if not fs.exists(source) or not fs.isDir(source) then
        fail("La carpeta de origen no existe")
    end

    local entries = {}
    collectFiles(source, "", entries)

    local output = fs.open(destination, "wb")

    if not output then
        fail("No se pudo crear el paquete")
    end

    -- Cabecera
    output.write(MAGIC)
    output.write(string.char(VERSION))

    for _, entry in ipairs(entries) do
        local path = entry.path
        local pathLength = #path

        if pathLength > 65535 then
            output.close()
            fail("Ruta demasiado larga: " .. path)
        end

        if entry.type == "D" then
            -- Directorio: 0x01
            output.write(string.char(1))
            output.write(encodeU16(pathLength))
            output.write(path)

        elseif entry.type == "F" then
            -- Archivo: 0x02
            output.write(string.char(2))
            output.write(encodeU16(pathLength))
            output.write(path)

            output.write(encodeU64(entry.size))

            writeFile(output, entry.full, entry.size)
        end
    end

    -- Fin del paquete: 0x00
    output.write(string.char(0))
    output.close()

    print("Empaquetado correctamente.")
    print("Elementos: " .. #entries)
    print("Archivo: " .. destination)
end

-- =========================================
-- VALIDACIÓN DE RUTAS
-- =========================================

local function validPath(path)
    if path == "" then return false end
    if path:sub(1, 1) == "/" then return false end
    if path:find("\\", 1, true) then return false end

    for part in path:gmatch("[^/]+") do
        if part == "." or part == ".." then
            return false
        end
    end

    return true
end

-- =========================================
-- DESEMPAQUETADO
-- =========================================

local function unpackFile(source, destination)
    if not fs.exists(source) or fs.isDir(source) then
        fail("El archivo fsPKG no existe")
    end

    local input = fs.open(source, "rb")

    if not input then
        fail("No se pudo abrir el paquete")
    end

    -- Verificar cabecera
    if readExact(input, 4) ~= MAGIC then
        fail("Magic inválido")
    end

    local version = readExact(input, 1):byte()

    if version ~= VERSION then
        fail("Versión fsPKG no compatible: " .. version)
    end

    fs.makeDir(destination)

    local count = 0

    while true do
        -- Leer tipo de entrada
        local kind = readExact(input, 1):byte()

        -- Fin del paquete
        if kind == 0 then
            break
        end

        if kind ~= 1 and kind ~= 2 then
            fail("Tipo de entrada desconocido: " .. kind)
        end

        -- Longitud y ruta
        local pathLength = decodeU16(readExact(input, 2))

        if pathLength < 1 then
            fail("Longitud de ruta inválida")
        end

        local relative = readExact(input, pathLength)

        if not validPath(relative) then
            fail("Ruta no permitida: " .. relative)
        end

        local target = fs.combine(destination, relative)

        if kind == 1 then
            -- Directorio
            if fs.exists(target) and not fs.isDir(target) then
                fail("Conflicto de directorio: " .. relative)
            end

            fs.makeDir(target)

        elseif kind == 2 then
            -- Archivo
            local size = decodeU64(readExact(input, 8))

            if size < 0 or size > MAX_SAFE_INTEGER then
                fail("Tamaño de archivo inválido")
            end

            if fs.exists(target) and fs.isDir(target) then
                fail("Conflicto de archivo: " .. relative)
            end

            local parent = fs.getDir(target)

            if parent ~= "" then
                fs.makeDir(parent)
            end

            copyFile(input, target, size)
        end

        count = count + 1
    end

    input.close()

    print("Desempaquetado correctamente.")
    print("Elementos: " .. count)
    print("Destino: " .. destination)
end

-- =========================================
-- INTERFAZ
-- =========================================

local command, source, destination = ...

if command == "pack" then
    if not source or not destination then
        print("Uso: fspkg pack <carpeta> <archivo.fsPKG>")
        return
    end

    pack(source, destination)

elseif command == "unpack" then
    if not source or not destination then
        print("Uso: fspkg unpack <archivo.fsPKG> <carpeta>")
        return
    end

    unpackFile(source, destination)

else
    print("fsPKG v2")
    print("")
    print("Comandos:")
    print(" fspkg pack <carpeta> <archivo.fsPKG>")
    print(" fspkg unpack <archivo.fsPKG> <carpeta>")
end
