local ConfigHandler = require("tf_clish.modules.ipif.config_handler")
local ShowHandler = require("tf_clish.modules.ipif.show_handler")
local Logger = require("tf_clish.core.logger")

local IpifModule = {}
IpifModule.__index = IpifModule

function IpifModule:new()
    local obj = {
        config_handler = ConfigHandler:new(),
        show_handler = ShowHandler:new()
    }
    setmetatable(obj, self)
    return obj
end

function IpifModule:handle_config(params)
    Logger.info("IPIF config command: " .. (params.ifname or "unknown"))
    return self.config_handler:handle(params)
end

function IpifModule:handle_show(params)
    Logger.info("IPIF show command: " .. (params.show_type or "unknown"))
    return self.show_handler:handle(params)
end

local default_instance = IpifModule:new()

local M = {}

function M.handle_config(params)
    return default_instance:handle_config(params)
end

function M.handle_show(params)
    return default_instance:handle_show(params)
end

return M