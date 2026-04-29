local Logger = require("tf_clish.core.logger")

local FdbArp = {}
FdbArp.__index = FdbArp

function FdbArp:new()
    local obj = {}
    setmetatable(obj, self)
    return obj
end

function FdbArp:get_arp_table()
    local arp_module = require("arp_module")
    local arp_json_str = arp_module.getJson()

    local dkjson = require("dkjson")
    local arp_data = dkjson.decode(arp_json_str, 1)

    if not arp_data then
        Logger.error("Failed to get ARP table")
        return nil
    end

    local result = {}
    for _, entry in ipairs(arp_data) do
        table.insert(result, {
            IP = entry.ip or "-",
            MAC = entry.mac or "-",
            Device = entry.device or "-"
        })
    end

    return result
end

function FdbArp:get_fdb_table(port_range)
    local br = require("bridge_module")

    local fdb_str = br.options["fdb"]("no")
    local dkjson = require("dkjson")
    local fdb_data = dkjson.decode(fdb_str, 1)

    if not fdb_data then
        Logger.error("Failed to get FDB table")
        return nil
    end

    local result = {}

    for _, entry in ipairs(fdb_data) do
        if entry.vlan then
            local port_name = entry.ifname or ""
            local port_num = port_name:match("lan(%d+)")

            if port_num then
                port_num = tonumber(port_num)

                if self:is_port_in_range(port_num, port_range) then
                    table.insert(result, {
                        Port = port_num,
                        MAC = entry.mac or "-",
                        VLAN = entry.vlan or "-",
                        Age = entry.age or "-"
                    })
                end
            end
        end
    end

    -- Сортировка по порту
    table.sort(result, function(a, b) return a.Port < b.Port end)

    return result
end

function FdbArp:get_packet_stats(port_range)
    local stat_params = {
        {file = "collisions",     label = "Collisions"},
        {file = "multicast",      label = "Multicast"},
        {file = "rx_bytes",       label = "RX Bytes"},
        {file = "rx_packets",     label = "RX Packets"},
        {file = "rx_dropped",     label = "RX Dropped"},
        {file = "rx_errors",      label = "RX Errors"},
        {file = "tx_bytes",       label = "TX Bytes"},
        {file = "tx_packets",     label = "TX Packets"},
        {file = "tx_dropped",     label = "TX Dropped"},
        {file = "tx_errors",      label = "TX Errors"}
    }

    local ports = self:get_ports_list(port_range)
    local stats = {}

    local base_path = "/sys/class/net/lan"
    local stat_path = "/statistics/"

    for _, port in ipairs(ports) do
        local port_data = {Port = port}

        for _, stat in ipairs(stat_params) do
            local file_path = base_path .. port .. stat_path .. stat.file
            local value = self:read_stat_file(file_path)
            port_data[stat.label] = value
        end

        table.insert(stats, port_data)
    end

    return stats
end

function FdbArp:get_ports_list(port_range)
    local ports = {}

    if not port_range then
        -- По умолчанию все порты 1-10
        for i = 1, 10 do
            table.insert(ports, i)
        end
        return ports
    end

    if port_range[3] == "all" then
        for i = 1, 10 do
            table.insert(ports, i)
        end
    elseif port_range[3] == "once" then
        table.insert(ports, tonumber(port_range[1]))
    elseif port_range[3] == "range" then
        for i = tonumber(port_range[1]), tonumber(port_range[2]) do
            table.insert(ports, i)
        end
    end

    return ports
end

function FdbArp:is_port_in_range(port, range)
    if not range then
        return true
    end

    local min_port = tonumber(range[1])
    local max_port = tonumber(range[2])

    return port >= min_port and port <= max_port
end

function FdbArp:read_stat_file(file_path)
    local f = io.open(file_path, "r")
    if not f then
        return "-"
    end

    local value = f:read("*a")
    f:close()

    -- Очистка значения
    value = value:gsub("\n", ""):gsub(",%s*$", "")

    return value ~= "" and value or "-"
end

return FdbArp