
local sys_info = require("core.system_info")
local validators = {}

-- ---------------------------------------------------------
-- 1. Валида тор списка портов (Замена PORT_NUM_LIST)
-- Превращает "1,3-5,8" в таблицу {1, 3, 4, 5, 8}
-- ---------------------------------------------------------
function validators.validate_port_list(input_str)
    -- Убираем все пробелы для надежности
    local clean_input = input_str:gsub("%s+", "")

    local parsed_ports = {}
    local used_ports = {} -- Для проверки дубликатов
    local max_port = sys_info.max_lan_ports -- Динамический предел!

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
            -- Одиночный порт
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

    -- Сортируем массив для порядка
    table.sort(parsed_ports)

    return true, parsed_ports
end

-- ---------------------------------------------------------
-- 2. Валидатор списка VLAN ID (Замена VLAN_ID_LIST)
-- ---------------------------------------------------------
function validators.validate_vlan_id_list(input_str)
    local clean_input = input_str:gsub("%s+", "")
    -- Добавляем поддержку слова "all" (любой регистр: all, ALL, All)
    if clean_input:lower() == "all" then
        return true, "all"
    end
    local parsed_vlans = {}
    local used_vlans = {}

    for part in string.gmatch(clean_input, "([^,]+)") do
        local start_vlan, end_vlan = string.match(part, "^(%d+)%-(%d+)$")

        if start_vlan and end_vlan then
            start_vlan, end_vlan = tonumber(start_vlan), tonumber(end_vlan)
            if start_vlan >= end_vlan then
                return false, "Неверный диапазон VLAN: " .. part
            end
            if end_vlan > 4094 or start_vlan < 1 then
                return false, "Ошибка: VLAN ID должен быть в диапазоне 1-4094."
            end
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
-- 3. Валидатор строк (Замена STRING) - поддержка кириллицы
-- Проверяет на отсутствие вредных спецсимволов.
-- ---------------------------------------------------------
function validators.validate_string_safe(input_str)
    -- Проверка на пустую строку
    if input_str == nil or input_str == "" then
        return false, "Строка не может быть пустой."
    end

    -- Запрещаем символы, которые могут сломать uci/shell (кавычки, пайпы, редиректы)
    -- Разрешаем: буквы (латиница/кириллица), цифры, пробелы, дефис, подчеркивание, точку
    -- В Lua 5.3+ паттерны работают с байтами. Если консоль в UTF-8, то кириллица пройдет
    -- проверку, если мы не будем строго ограничивать диапазон только ASCII.

    if input_str:match("[\\/\"'`$|><;]") then
        return false, "Строка содержит недопустимые символы (\\, /, \", ', `, $, |, >, <, ;)."
    end

    -- Проверка длины (например, до 64 символов)
    -- Используем utf8.len если доступно (Lua 5.3), иначе просто #
    local len = (utf8 and utf8.len) and utf8.len(input_str) or #input_str
    if len > 16 then
        return false, "Длина строки превышает лимит (64 символа)."
    end

    return true, input_str
end

-- ---------------------------------------------------------
-- Центральный диспетчер валидации (вызывается из parser.lua)
-- ---------------------------------------------------------
function validators.check(value, validator_type)
    if validator_type == "PORT_NUM_LIST" then
        return validators.validate_port_list(value)
    elseif validator_type == "VLAN_ID_LIST" then
        return validators.validate_vlan_id_list(value)
    elseif validator_type == "STRING_SAFE" then
        return validators.validate_string_safe(value)
    -- Сюда будем добавлять IP_ADDR, MAC_ADDR и т.д.
    end

    -- Если тип неизвестен, пропускаем как есть (или можно выдавать ошибку)
    return true, value
end

return validators