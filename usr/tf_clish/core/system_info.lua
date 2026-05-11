-- /usr/tf_clish/core/system_info.lua
local sys_info = {}
local ubus = require("core.ubus_client")

sys_info.max_lan_ports = 0
sys_info.max_sfp_ports = 0
sys_info.device_model = "Unknown"

-- Функция инициализации (вызывается при старте CLI)
function sys_info.init()
    local net = ubus.call("uci", "get", { config = "network" })

    -- Жесткий контроль: если ubus мертв, завершаем работу
    if not net or not net.values then
        print("\27[31mFATAL ERROR: Cannot connect to UBUS or read network config. Exiting.\27[0m")
        os.exit(1)
    end

    local max_p = 0
    -- Парсим неизменяемую секцию config device 'switch'
    for _, sec in pairs(net.values) do
        if sec[".type"] == "device" and sec.name == "switch" then
            if type(sec.ports) == "table" then
                for _, port_str in ipairs(sec.ports) do
                    local p = tonumber(string.match(port_str, "lan(%d+)"))
                    if p and p > max_p then
                        max_p = p
                    end
                end
            end
            break -- Нашли свитч, выходим из цикла
        end
    end

    -- Если конфигурация свитча сломана или пуста
    if max_p == 0 then
        print("\27[31mFATAL ERROR: Invalid or missing 'switch' configuration in UCI. Exiting.\27[0m")
        os.exit(1)
    end

    -- Сохраняем в глобальную таблицу
    sys_info.max_lan_ports = max_p
end

function sys_info.get_total_ports()
    return sys_info.max_lan_ports + sys_info.max_sfp_ports
end

return sys_info