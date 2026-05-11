-- /usr/tf_clish/modules/vlan/handler.lua
local handler = {}
local ubus = require("core.ubus_client")
local printer = require("core.printer")
local i18n = require("core.i18n")
local logger = require("core.logger")
local T = i18n.T

-------------------------------------------------------------------------
-- ХЕЛПЕРЫ (Внутренние функции бизнес-логики)
-------------------------------------------------------------------------

-- 1. Проверка существования VLAN
local function is_vlan_exist(net_config, vid)
    local sec_name = "vlan" .. vid
    return net_config.values[sec_name] ~= nil
end

local function get_interface_for_vlan(net_config, vid)
    local target_dev = "switch." .. vid
    for sec_name, sec_data in pairs(net_config.values) do
        if sec_data[".type"] == "interface" and sec_data.device == target_dev then
            return sec_name -- Возвращаем имя интерфейса (например, "Mngt")
        end
    end
    return nil
end

local function create_vlan(vid)
    local vlan_sec = "vlan" .. vid
    local switch_sec = "switch" .. vid

    logger.debug("UBUS_CMD: ubus call uci add '{\"config\":\"network\",\"type\":\"bridge-vlan\",\"name\":\"" .. vlan_sec .. "\"}'")
    ubus.call("uci", "add", { config = "network", type = "bridge-vlan", name = vlan_sec })

    logger.debug("UBUS_CMD: ubus call uci set '{\"config\":\"network\",\"section\":\"" .. vlan_sec .. "\",\"values\":{\"device\":\"switch\",\"vlan\":\"" .. vid .. "\",\"state\":\"enable\",\"descr\":\"VLAN " .. vid .. "\"}}'")
    ubus.call("uci", "set", {
        config = "network", section = vlan_sec,
        values = { device = "switch", vlan = vid, state = "enable", descr = "VLAN " .. vid }
    })

    logger.debug("UBUS_CMD: ubus call uci add '{\"config\":\"network\",\"type\":\"device\",\"name\":\"" .. switch_sec .. "\"}'")
    ubus.call("uci", "add", { config = "network", type = "device", name = switch_sec })

    logger.debug("UBUS_CMD: ubus call uci set '{\"config\":\"network\",\"section\":\"" .. switch_sec .. "\",\"values\":{\"name\":\"switch." .. vid .. "\",\"type\":\"8021q\",\"ifname\":\"switch\",\"vid\":\"" .. vid .. "\",\"macaddr\":\"C0:11:A6:00:00:00\"}}'")
    ubus.call("uci", "set", {
        config = "network", section = switch_sec,
        values = { name = "switch." .. vid, type = "8021q", ifname = "switch", vid = vid, macaddr = "C0:11:A6:00:00:00" }
    })

    printer.info(T("VLAN " .. vid .. " has been automatically created.", "VLAN " .. vid .. " был автоматически создан."))
end

local function update_port_map(port_map, req_ports, action, tag_type)
    if not req_ports then return end

    for _, p_num in ipairs(req_ports) do
        local old_val = port_map[p_num] or "None"
        if action == "delete" or tag_type == "not_member" then
            port_map[p_num] = nil
            logger.debug(string.format("  Port %d: %s -> Removed", p_num, old_val))
        elseif tag_type == "untagged" then
            port_map[p_num] = "U"
            logger.debug(string.format("  Port %d: %s -> Untagged", p_num, old_val))
        elseif tag_type == "tagged" then
            port_map[p_num] = "T"
            logger.debug(string.format("  Port %d: %s -> Tagged", p_num, old_val))
        end
    end
end

-- 2. Защита от дублей нетегированных портов (Главное правило 802.1Q)
local function check_untagged_conflict(net_config, target_vid, req_ports)
    for _, sec_data in pairs(net_config.values) do
        if sec_data[".type"] == "bridge-vlan" and tostring(sec_data.vlan) ~= target_vid and sec_data.ports then
            local ports = type(sec_data.ports) == "table" and sec_data.ports or {sec_data.ports}
            for _, port_str in ipairs(ports) do
                -- Если в конце нет ":t", значит порт нетегированный
                if not port_str:match(":t$") then
                    local p_num = tonumber(port_str:match("lan(%d+)"))
                    for _, req_p in ipairs(req_ports) do
                        if req_p == p_num then
                            local err_en = string.format("Conflict: Port %d is already untagged in VLAN %s.", p_num, sec_data.vlan)
                            local err_ru = string.format("Конфликт: Порт %d уже является нетегированным в VLAN %s.", p_num, sec_data.vlan)
                            return false, T(err_en, err_ru)
                        end
                    end
                end
            end
        end
    end
    return true
end

-- 4. Чтение текущих портов в Hash Map (port_map[1] = "U")
local function get_current_port_map(net_config, vid)
    local map = {}
    local vlan_sec = "vlan" .. vid
    if not net_config.values[vlan_sec] or not net_config.values[vlan_sec].ports then return map end

    local p_data = net_config.values[vlan_sec].ports
    if type(p_data) == "string" then p_data = {p_data} end

    for _, p_str in ipairs(p_data) do
        local p_num = tonumber(p_str:match("lan(%d+)"))
        if p_num then
            map[p_num] = p_str:match(":t$") and "T" or "U"
        end
    end
    return map
end

-- 6. Конвертация Hash Map обратно в UCI массив и сохранение
local function save_port_map_to_uci(vid, port_map)
    local new_ports = {}
    local sorted_keys = {}

    for k, _ in pairs(port_map) do table.insert(sorted_keys, k) end
    table.sort(sorted_keys)

    for _, p_num in ipairs(sorted_keys) do
        local suffix = (port_map[p_num] == "T") and ":t" or ""
        table.insert(new_ports, "lan" .. p_num .. suffix)
    end

    -- Формируем строку для лога (просто чтобы показать массив в консоли)
    local ports_str = "[]"
    if #new_ports > 0 then
        ports_str = "[\"" .. table.concat(new_ports, "\",\"") .. "\"]"
    end

    logger.debug("UBUS_CMD: ubus call uci set '{\"config\":\"network\",\"section\":\"vlan" .. vid .. "\",\"values\":{\"ports\":" .. ports_str .. "}}'")

    ubus.call("uci", "set", { config = "network", section = "vlan"..vid, values = { ports = new_ports } })
end

-------------------------------------------------------------------------
-- ЭКСПОРТ (Публичные обработчики для парсера)
-------------------------------------------------------------------------

function handler.config_action(context)
    local net_config = ubus.call("uci", "get", { config = "network" })
    if not net_config then return false, T("UCI Error", "Ошибка UCI") end

    -- Определяем действие
    local action = context.add and "add" or (context.edit and "edit" or (context.delete and "delete" or nil))
    local tag_type = context.untagged and "untagged" or (context.tagged and "tagged" or (context.not_member and "not_member" or nil))
    local req_ports = context.ports

    logger.debug("Action: " .. tostring(action) .. " | Tag: " .. tostring(tag_type))

    for _, vid_num in ipairs(context.vlan_ids) do
        local vid = tostring(vid_num)
        local vlan_exists = is_vlan_exist(net_config, vid)

        logger.debug("Processing VID: " .. vid .. " (Exists: " .. tostring(vlan_exists) .. ")")

        -- Валидация Edit/Delete
        if (action == "edit" or action == "delete") and not vlan_exists then
            return false, T("VLAN " .. vid .. " not found.", "VLAN " .. vid .. " не найден.")
        end

        -- Вызов создания
        if action == "add" and not vlan_exists then
            create_vlan(vid)
        end

        -- Логика редактирования портов
        if req_ports then
            logger.debug("Updating ports for VLAN " .. vid .. "...")
            local port_map = get_current_port_map(net_config, vid)
            update_port_map(port_map, req_ports, action, tag_type)
            save_port_map_to_uci(vid, port_map)
        end

        -- Логика полного удаления VLAN (ваша проверка на единственный VLAN и mngt)
        if action == "delete" and tag_type == nil then
            logger.debug("Full deletion requested for VLAN " .. vid)
            -- [Здесь ваш код проверок безопасности из прошлого сообщения]
            ubus.call("uci", "delete", { config = "network", section = "vlan" .. vid })
            ubus.call("uci", "delete", { config = "network", section = "switch" .. vid })
        end
    end

    -- uci commit ЗАКОММЕНТИРОВАН по вашей просьбе
    -- ubus.call("uci", "commit", { config = "network" })

    printer.success(T("Candidate config updated. Use 'commit' to apply.", "Предварительная конфигурация обновлена. Используйте 'commit' для применения."))
    return true
end


-- Обработка команды: network vlan show configuration [all | vlan_id X]
function handler.show_configuration(context)
    local net_config = ubus.call("uci", "get", { config = "network" })
    if not net_config then return false, T("Failed to access UCI.", "Ошибка доступа к UCI.") end

    local is_filtered = (context.vlan_ids ~= nil and context.vlan_ids ~= "all")
    local req_map = {}
    if is_filtered then
        for _, vid in ipairs(context.vlan_ids) do req_map[tostring(vid)] = true end
    end

    local found_vlans = {}

    -- Собираем данные
    for sec_name, sec_data in pairs(net_config.values) do
        if sec_data[".type"] == "bridge-vlan" or sec_data[".type"] == "switch_vlan" then
            local vid_str = tostring(sec_data.vlan)

            if not is_filtered or req_map[vid_str] then
                local ports_str = ""
                if type(sec_data.ports) == "table" then
                    ports_str = table.concat(sec_data.ports, ", ")
                elseif type(sec_data.ports) == "string" then
                    ports_str = sec_data.ports
                end

                -- Ищем, не привязан ли сюда L3-интерфейс
                local iface = get_interface_for_vlan(net_config, vid_str) or "-"

                table.insert(found_vlans, {
                    vid = sec_data.vlan,
                    name = sec_data.descr or sec_data.description or "default",
                    ports = ports_str,
                    mngt = iface
                })

                if is_filtered then req_map[vid_str] = false end
            end
        end
    end

    -- Отрисовка
    if #found_vlans > 0 then
        table.sort(found_vlans, function(a, b) return tonumber(a.vid) < tonumber(b.vid) end)

        printer.info(string.format("%-8s | %-12s | %-12s | %-30s", "VLAN ID", "Name", "Mngt Iface", "Ports"))
        printer.info(string.rep("-", 70))
        for _, v in ipairs(found_vlans) do
            printer.info(string.format("%-8s | %-12s | %-12s | %-30s", v.vid, v.name, v.mngt, v.ports))
        end
    end

    -- Ошибки для ненайденных
    if is_filtered then
        for vid_str, not_found in pairs(req_map) do
            if not_found then
                printer.warning(T("VLAN " .. vid_str .. " not found.", "VLAN " .. vid_str .. " не найден."))
            end
        end
    end

    if is_filtered and #found_vlans == 0 then return false, T("Specified VLANs not found.", "Указанные VLAN не найдены.") end
    return true
end

-- Обработка команды: network mngt_vlan interface <ifname> vlan_id <vid> action ...
-- Обработка команды: network config mngt_vlan interface <ifname> vlan_id <vid> action ...
function handler.mngtVlan_handler(context)
    local net_config = ubus.call("uci", "get", { config = "network" })
    if not net_config then return false, T("Failed to access UCI.", "Ошибка доступа к UCI.") end

    local ifname = context.ifname
    local vid = tostring(context.vlan_ids[1]) -- Управляющий интерфейс вешается на один VLAN

    if #context.vlan_ids > 1 then
        return false, T("Select only one VLAN ID for management.", "Для управления можно выбрать только один VLAN ID.")
    end

    local action = context.add and "add" or (context.edit and "edit" or "delete")
    local vlan_exists = is_vlan_exist(net_config, vid)
    local iface_exists = (net_config.values[ifname] ~= nil)

    -- Guard: VLAN должен существовать для привязки
    if (action == "add" or action == "edit") and not vlan_exists then
        return false, T("VLAN " .. vid .. " does not exist.", "VLAN " .. vid .. " не существует. Сначала создайте его.")
    end

    if action == "add" then
        if iface_exists then return false, T("Interface already exists.", "Интерфейс " .. ifname .. " уже существует.") end

        -- Шаг 1: Явно создаем секцию интерфейса через UBUS
        logger.debug("UBUS_CMD: ubus call uci add '{\"config\":\"network\",\"type\":\"interface\",\"name\":\"" .. ifname .. "\"}'")
        ubus.call("uci", "add", { config = "network", type = "interface", name = ifname })

        -- Шаг 2: Наполняем её параметрами
        logger.debug("UBUS_CMD: ubus call uci set '{\"config\":\"network\",\"section\":\"" .. ifname .. "\",\"values\":{\"device\":\"switch." .. vid .. "\",\"proto\":\"static\"}}'")
        ubus.call("uci", "set", {
            config = "network", section = ifname,
            values = { device = "switch." .. vid, proto = "static" }
        })

        printer.warning(T(
            "Interface created. Please configure IP via 'ipif' module.",
            "Управляющий интерфейс создан. IP-адрес необходимо настроить в модуле интерфейсов."
        ))

    elseif action == "edit" then
        if not iface_exists then return false, T("Interface not found.", "Интерфейс " .. ifname .. " не найден.") end

        logger.debug("UBUS_CMD: ubus call uci set '{\"config\":\"network\",\"section\":\"" .. ifname .. "\",\"values\":{\"device\":\"switch." .. vid .. "\"}}'")
        ubus.call("uci", "set", {
            config = "network", section = ifname,
            values = { device = "switch." .. vid }
        })

    elseif action == "delete" then
        if not iface_exists then return false, T("Interface not found.", "Интерфейс " .. ifname .. " не найден.") end

        logger.debug("UBUS_CMD: ubus call uci delete '{\"config\":\"network\",\"section\":\"" .. ifname .. "\"}'")
        ubus.call("uci", "delete", { config = "network", section = ifname })
    end

    return true, T("Management VLAN updated.", "Управляющий VLAN успешно обновлен.")
end

-- Обработка команды: network vlan config vlanid X name Y
function handler.config_name(context)
    local name = context.vlan_name
    for _, vid in ipairs(context.vlan_ids) do
        local sec_name = "vlan" .. tostring(vid)
        ubus.call("uci", "set", { config = "network", section = sec_name, values = { descr = name } })
    end
    -- ubus.call("uci", "commit", { config = "network" }) -- Закомментировано по вашей логике транзакций
    printer.success(T("VLAN name successfully updated in candidate config.", "Имя VLAN успешно обновлено в предварительной конфигурации."))
    return true
end

-- Обработка команды: network vlan config vlanid X state Y
function handler.config_state(context)
    local state = context.vlan_state
    for _, vid in ipairs(context.vlan_ids) do
        local sec_name = "vlan" .. tostring(vid)
        ubus.call("uci", "set", { config = "network", section = sec_name, values = { state = state } })
    end
    -- ubus.call("uci", "commit", { config = "network" })
    printer.success(T("VLAN state successfully updated.", "Состояние VLAN успешно обновлено."))
    return true
end

return handler