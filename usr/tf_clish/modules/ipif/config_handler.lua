local Interface = require("tf_clish.modules.ipif.interface")
local Validator = require("tf_clish.core.validators")
local Logger = require("tf_clish.core.logger")
local UbusClient = require("tf_clish.core.ubus_client")

local ConfigHandler = {}

function ConfigHandler:new()
    local obj = {}
    setmetatable(obj, self)
    self.__index = self
    return obj
end

function ConfigHandler:handle(params)
    local ifname = params.ifname
    local proto = params.proto

    if not ifname then
        return self:error_response("Interface name is required")
    end

    local iface = Interface:new(ifname)

    if not iface:exists() then
        return self:error_response("Interface not found: " .. ifname)
    end

    if iface:is_loopback() then
        return self:error_response("Interface 'loopback' cannot be modified")
    end

    local result
    if proto == "static" then
        result = self:configure_static(iface, params)
    elseif proto == "dhcp" then
        result = self:configure_dhcp(iface, params)
    else
        return self:error_response("Unknown protocol: " .. (proto or "nil"))
    end

    -- ВАЖНО: После изменения конфигурации делаем commit
  if result.status == "success" then
    print("DEBUG: Committing changes...")
    local commit_result, commit_err = UbusClient.uci_commit("network")

    if commit_err then
        Logger.warn("Failed to commit changes: " .. tostring(commit_err))
    else
        print("DEBUG: Changes committed successfully")

        -- Перезагружаем сеть
        UbusClient.network_reload()
    end
end

    return result
end

function ConfigHandler:configure_static(iface, params)
    Logger.info("Configuring static IP for: " .. iface.name)

    -- Выводим текущую конфигурацию для отладки
    print("DEBUG: Current config:")
    if iface.config then
        for k, v in pairs(iface.config) do
            print("  " .. k .. " = " .. tostring(v))
        end
    end

    -- Валидация IP
    if params.ip and not Validator:is_valid_ip(params.ip) then
        return self:error_response("Invalid IP address: " .. params.ip)
    end

    -- Валидация маски
    local mask = nil
    if params.netmask then
        local mask_type, mask_value = Validator:parse_ip_mask(params.netmask)
        if mask_type == "error" then
            return self:error_response("Invalid netmask: " .. params.netmask)
        end
        mask = mask_value
        print("DEBUG: Parsed mask: " .. tostring(mask))
    end

    -- Валидация gateway
    if params.gateway and not Validator:is_valid_ip(params.gateway) then
        return self:error_response("Invalid gateway: " .. params.gateway)
    end

    -- Валидация DNS
    if params.dns and not Validator:is_valid_ip(params.dns) then
        return self:error_response("Invalid DNS: " .. params.dns)
    end

    -- Проверка обязательных параметров
    if not params.ip and not iface.config.ipaddr then
        return self:error_response("IP address is mandatory for static configuration")
    end

    if not params.netmask and not iface.config.netmask then
        return self:error_response("Netmask is mandatory for static configuration")
    end

    -- Установка протокола
    print("DEBUG: Setting protocol to static...")
    local success, msg = iface:set_protocol("static")
    if not success then
        return self:error_response(msg)
    end

    -- Небольшая задержка
    os.execute("sleep 0.5")

    -- Установка параметров
    local static_params = {
        ip = params.ip,
        netmask = mask,
        gateway = params.gateway,
        dns = params.dns
    }

    print("DEBUG: Setting static params:")
    for k, v in pairs(static_params) do
        if v then
            print("  " .. k .. " = " .. tostring(v))
        end
    end

    success, msg = iface:set_static_params(static_params)
    if not success then
        return self:error_response(msg)
    end

    return self:success_response("Static IP configured for " .. iface.name)
end

function ConfigHandler:configure_dhcp(iface, params)
    Logger.info("Configuring DHCP for: " .. iface.name)

    local success, msg = iface:remove_static_params()
    if not success then
        Logger.warn("Failed to remove old options: " .. msg)
    end

    os.execute("sleep 0.5")

    success, msg = iface:set_protocol("dhcp")
    if not success then
        return self:error_response(msg)
    end

    return self:success_response("DHCP configured for " .. iface.name)
end

function ConfigHandler:success_response(message)
    return {
        status = "success",
        message = message
    }
end

function ConfigHandler:error_response(message)
    Logger.error(message)
    return {
        status = "error",
        message = message
    }
end

return ConfigHandler