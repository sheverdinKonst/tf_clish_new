local UbusClient = require("tf_clish.core.ubus_client")
local Logger = require("tf_clish.core.logger")

local Interface = {}
Interface.__index = Interface

function Interface:new(name)
    local obj = {
        name = name,
        config = nil,
        status = nil
    }
    setmetatable(obj, self)

    if name then
        obj:load_config()
        obj:load_status()
    end

    return obj
end

function Interface:load_config()
    if not self.name then return false end

    print("DEBUG interface: Loading config for " .. self.name)

    -- Используем прямой вызов ubus для получения конфигурации
    local result, err = UbusClient.uci_get_all("network", "interface", self.name)

    if err or not result then
        Logger.error("Failed to load config for interface: " .. self.name)
        print("DEBUG interface: Config load failed: " .. tostring(err))
        return false
    end

    print("DEBUG interface: Config loaded successfully")
    self.config = result.values or {}
    return true
end

function Interface:load_status()
    print("DEBUG interface: Loading status for " .. self.name)

    -- Используем специальный метод для network dump
    local result, err = UbusClient.network_dump()

    if err or not result then
        Logger.error("Failed to get network dump")
        print("DEBUG interface: Network dump failed: " .. tostring(err))
        return false
    end

    local interfaces = result.interface or {}

    for _, iface in ipairs(interfaces) do
        if iface.interface == self.name then
            self.status = iface
            print("DEBUG interface: Status found for " .. self.name)
            return true
        end
    end

    print("DEBUG interface: Status not found for " .. self.name)
    return false
end

function Interface:get_all_interfaces()
    print("DEBUG interface: Getting all interfaces")

    local result, err = UbusClient.network_dump()

    if err or not result then
        Logger.error("Failed to get interfaces list")
        print("DEBUG interface: get_all_interfaces failed: " .. tostring(err))
        return nil
    end

    print("DEBUG interface: Got " .. #result.interface .. " interfaces")
    return result.interface or {}
end

function Interface:exists()
    if not self.config then
        print("DEBUG interface: Config is nil, interface doesn't exist")
        return false
    end

    local exists = next(self.config) ~= nil
    print("DEBUG interface: Interface " .. self.name .. " exists: " .. tostring(exists))
    return exists
end

function Interface:is_loopback()
    return self.name == "loopback"
end

function Interface:set_protocol(proto)
    if not self:exists() then
        return false, "Interface not found: " .. self.name
    end

    if self:is_loopback() then
        return false, "Cannot modify loopback interface"
    end

    local params = {
        proto = proto
    }

    local result, err = UbusClient.uci_set("network", self.name, params, "interface")
    if err then
        Logger.error("Failed to set protocol for " .. self.name .. ": " .. err)
        return false, "Failed to set protocol"
    end

    return true, "Protocol set to " .. proto
end

function Interface:set_static_params(params)
    local values = {}

    -- Добавляем только те параметры, которые переданы
    if params.ip then
        values.ipaddr = params.ip
        print("DEBUG: Setting ipaddr = " .. params.ip)
    end

    if params.netmask then
        values.netmask = tostring(params.netmask)
        print("DEBUG: Setting netmask = " .. tostring(params.netmask))
    end

    if params.gateway then
        values.gateway = params.gateway
        print("DEBUG: Setting gateway = " .. params.gateway)
    end

    if params.dns then
        values.dns = params.dns
        print("DEBUG: Setting dns = " .. params.dns)
    end

    -- Всегда обновляем протокол
    values.proto = "static"

    if next(values) == nil then
        return false, "No parameters to set"
    end

    print("DEBUG: Values to set:")
    for k, v in pairs(values) do
        print("  " .. k .. " = " .. tostring(v))
    end

    local result, err = UbusClient.uci_set("network", self.name, values, "interface")
    if err then
        Logger.error("Failed to set static params: " .. tostring(err))
        return false, "Failed to set parameters: " .. tostring(err)
    end

    return true, "Static parameters set"
end

function Interface:remove_static_params()
    local options_to_remove = {}
    local static_options = {"ipaddr", "netmask", "gateway", "dns"}

    for _, option in ipairs(static_options) do
        if self.config and self.config[option] then
            table.insert(options_to_remove, option)
        end
    end

    if #options_to_remove == 0 then
        return true, "No static options to remove"
    end

    local result, err = UbusClient.uci_delete("network", self.name, options_to_remove)
    if err then
        Logger.warn("Failed to remove static options: " .. err)
        return false, "Failed to remove old options"
    end

    return true, "Old options removed"
end

function Interface:get_ip_addresses()
    if not self.status then return {} end

    local addresses = {}
    if self.status["ipv4-address"] then
        for _, addr in ipairs(self.status["ipv4-address"]) do
            table.insert(addresses, {
                address = addr.address,
                mask = addr.mask
            })
        end
    end

    return addresses
end

function Interface:get_dns_servers()
    if not self.status then return {} end
    return self.status["dns-server"] or {}
end

function Interface:get_routes()
    if not self.status then return {} end
    return self.status.route or {}
end

function Interface:to_table()
    local addresses = self:get_ip_addresses()
    local dns = self:get_dns_servers()
    local routes = self:get_routes()

    local addr_str = "-"
    if #addresses > 0 then
        local addr_parts = {}
        for _, addr in ipairs(addresses) do
            table.insert(addr_parts, addr.address .. "/" .. addr.mask)
        end
        addr_str = table.concat(addr_parts, ", ")
    end

    local dns_str = #dns > 0 and table.concat(dns, ", ") or "-"

    local gateway_str = "-"
    for _, route in ipairs(routes) do
        if route.nexthop and route.target == "0.0.0.0" then
            gateway_str = route.nexthop
            break
        end
    end

    return {
        Interface = self.name,
        Device = self.status and self.status.device or "-",
        Protocol = self.status and self.status.proto or "-",
        Status = (self.status and self.status.up) and "UP" or "DOWN",
        IP_Address = addr_str,
        Gateway = gateway_str,
        DNS = dns_str
    }
end

return Interface