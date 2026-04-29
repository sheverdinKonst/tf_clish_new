#!/usr/bin/lua

-- Настройка путей для поиска модулей
package.path = "/usr/share/tf_clish/?.lua;" ..
               "/usr/share/tf_clish/?/init.lua;" ..
               package.path

local Logger = require("tf_clish.core.logger")
local Renderer = require("tf_clish.core.renderer")
local Parser = require("tf_clish.core.parser")

local function main()
    Logger.info("Dispatcher started")

    -- Парсинг аргументов
    local params = Parser.parse_args(arg)
    Logger.info("Command: " .. (params.raw or "unknown"))

    -- Проверка обязательных параметров
    if not params.module then
        Renderer.error("Missing 'module' parameter")
        os.exit(1)
    end

    if not params.command then
        Renderer.error("Missing 'command' parameter")
        os.exit(1)
    end

    -- Логирование команды
    Logger.log_command_entry(params)

    -- Загрузка модуля
    local module_path = "tf_clish.modules." .. params.module
    local ok, Module = pcall(require, module_path)

    if not ok then
        local msg = "Module not found: " .. params.module
        Logger.error(msg)
        Renderer.error(msg)
        os.exit(1)
    end

    -- Вызов обработчика
    local result
    if params.command == "config" then
        result = Module.handle_config(params)
    elseif params.command == "show" then
        result = Module.handle_show(params)
    else
        result = {
            status = "error",
            message = "Unknown command type: " .. tostring(params.command)
        }
    end

    -- Рендеринг результата
    if params.command == "show" then
        Renderer.render_show(result)
    else
        Renderer.render_config(result)
    end

    -- Логирование результата
    Logger.log_command_result(params, result)

    -- Завершение
    if result.status == "error" then
        os.exit(1)
    else
        os.exit(0)
    end
end

local ok, err = pcall(main)
if not ok then
    io.stderr:write("FATAL ERROR: " .. tostring(err) .. "\n")
    os.exit(1)
end