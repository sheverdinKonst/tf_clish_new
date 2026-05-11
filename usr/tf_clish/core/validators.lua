local sys_info = require("core.system_info")
local ubus = require("core.ubus_client")
local validators = {}

-- ---------------------------------------------------------
-- 1. Валидатор списка портов (PORT_NUM_LIST)
-- Превращает "1,3-5,8" в таблицу {1, 3, 4, 5, 8}
-- ---------------------------------------------------------
-- Динамическое получение количества портов из UCI (network -> device 'switch')
local function get_max_ports_from_uci()
    local net = ubus.call("uci", "get", { config = "network" })
    local max_p = 8 -- Безопасный fallback по умолчанию

    if net and net.values then
        for _, sec in pairs(net.values) do
            -- Ищем неизменяемую секцию config device 'switch'
            if sec[".type"] == "device" and sec.name == "switch" then
                if type(sec.ports) == "table" then
                    -- Перебираем list ports 'lanX'
                    for _, port_str in ipairs(sec.ports) do
                        local p = tonumber(string.match(port_str, "lan(%d+)"))
                        if p and p > max_p then
                            max_p = p
                        end
                    end
                end
                break -- Нашли нужную секцию, дальше искать не нужно
            end
        end
    end
    return max_p
end

-- Кэшируем значение при старте сессии (чтобы не дергать ubus при каждом вводе буквы)
local SYSTEM_MAX_PORTS = get_max_ports_from_uci()

function validators.validate_port_list(input_str)
    local clean_input = input_str:gsub("%s+", "")
    local parsed_ports = {}
    local used_ports = {}
    local max_port = sys_info.max_lan_ports

    for part in string.gmatch(clean_input, "([^,]+)") do
        local start_port, end_port = string.match(part, "^(%d+)%-(%d+)$")

        if start_port and end_port then
            start_port, end_port = tonumber(start_port), tonumber(end_port)

            if start_port >= end_port then
                return false, "Неверный диапазон: начало ("..start_port..") должно быть меньше конца ("..end_port..")."
            end
            if end_port > max_port then
                return false, "Превышение лимита: порт " .. end_port .. " не существует (максимум " .. max_port .. ")."
            end

            for p = start_port, end_port do
                if not used_ports[p] then
                    table.insert(parsed_ports, p)
                    used_ports[p] = true
                end
            end
        else
            local port = tonumber(part)
            if not port then
                return false, "Синтаксическая ошибка: '" .. part .. "' не является номером порта."
            end
            if port < 1 or port > max_port then
                return false, "Ошибка: порт " .. port .. " вне допустимого диапазона (1-" .. max_port .. ")."
            end

            if not used_ports[port] then
                table.insert(parsed_ports, port)
                used_ports[port] = true
            end
        end
    end

    table.sort(parsed_ports)
    return true, parsed_ports
end

-- ---------------------------------------------------------
-- 2. Валидатор списка VLAN ID (VLAN_ID_LIST)
-- ---------------------------------------------------------
function validators.validate_vlan_id_list(input_str)
    local clean_input = input_str:gsub("%s+", "")
    if clean_input:lower() == "all" then
        return true, "all"
    end
    local parsed_vlans = {}
    local used_vlans = {}

    for part in string.gmatch(clean_input, "([^,]+)") do
        local start_vlan, end_vlan = string.match(part, "^(%d+)%-(%d+)$")

        if start_vlan and end_vlan then
            start_vlan, end_vlan = tonumber(start_vlan), tonumber(end_vlan)
            if start_vlan >= end_vlan then return false, "Неверный диапазон VLAN: " .. part end
            if end_vlan > 4094 or start_vlan < 1 then return false, "Ошибка: VLAN ID должен быть в диапазоне 1-4094." end
            for v = start_vlan, end_vlan do
                if not used_vlans[v] then
                    table.insert(parsed_vlans, v)
                    used_vlans[v] = true
                end
            end
        else
            local vlan = tonumber(part)
            if not vlan then return false, "Ошибка: '" .. part .. "' не является VLAN ID." end
            if vlan < 1 or vlan > 4094 then return false, "Ошибка: VLAN ID " .. vlan .. " вне диапазона (1-4094)." end

            if not used_vlans[vlan] then
                table.insert(parsed_vlans, vlan)
                used_vlans[vlan] = true
            end
        end
    end

    table.sort(parsed_vlans)
    return true, parsed_vlans
end

-- ---------------------------------------------------------
-- 3. Валидатор строгих системных имен (STRING_SAFE)
-- ТОЛЬКО латиница, цифры, дефис и подчеркивание. Макс 16 символов.
-- Для названий интерфейсов и системных секций.
-- ---------------------------------------------------------
function validators.validate_string_safe(input_str)
    if input_str == nil or input_str == "" then
        return false, "Строка не может быть пустой."
    end
    -- Блокируем любые не-ASCII символы (кириллицу) и спецсимволы
    if input_str:match("[^%w%-_%.]") or input_str:match("[%z\128-\255]") then
        return false, "Ошибка: Для системных имен используйте только латинские буквы, цифры, '-' и '_'."
    end
    if #input_str > 16 then
        return false, "Длина системного имени превышает лимит (16 символов)."
    end
    return true, input_str
end

-- ---------------------------------------------------------
-- 4. Валидатор пользовательского текста (STRING_UTF8)
-- Разрешает кириллицу, но блокирует инъекции команд shell. Макс 64 символа.
-- Для описаний (descr), имен VLAN и комментариев.
-- ---------------------------------------------------------
function validators.validate_string_utf8(input_str)
    if input_str == nil or input_str == "" then
        return false, "Строка не может быть пустой."
    end
    if input_str:match("[\\/\"'`$|><;]") then
        return false, "Строка содержит недопустимые символы (\\, /, \", ', `, $, |, >, <, ;)."
    end

    local len = (utf8 and utf8.len) and utf8.len(input_str) or #input_str
    if len > 64 then
        return false, "Длина описания превышает лимит (64 символа)."
    end
    return true, input_str
end

-- ---------------------------------------------------------
-- Центральный диспетчер валидации
-- ---------------------------------------------------------
function validators.check(value, validator_type)
    if validator_type == "PORT_NUM_LIST" then return validators.validate_port_list(value) end
    if validator_type == "VLAN_ID_LIST"  then return validators.validate_vlan_id_list(value) end
    if validator_type == "STRING_SAFE"   then return validators.validate_string_safe(value) end
    if validator_type == "STRING_UTF8"   then return validators.validate_string_utf8(value) end

    return true, value
end

return validators