local M = {}
local ubus = require("core.ubus_client")

local LOG_LEVELS = {
    DEBUG = 1,
    INFO = 2,
    WARN = 3,
    ERROR = 4,
    FATAL = 5
}

-- Значения по умолчанию (будут перезаписаны из UCI)
local current_level = LOG_LEVELS.INFO
local log_file = "/var/log/tf_clish.log"
local cmd_log_file = "/var/log/tf_clish_commands.log"
local log_commands_enabled = false
local console_debug_enabled = false

local config_initialized = false

-- Читаем конфиг UCI только один раз
local function init_config()
    if config_initialized then return end
    local config = ubus.call("uci", "get", { config = "tf_clish" })

    if config and config.values and config.values.main then
        local main = config.values.main

        -- Читаем пути к файлам
        if main.log_file then log_file = main.log_file end
        if main.cmd_log_file then cmd_log_file = main.cmd_log_file end

        -- Читаем уровень логирования (если не задан или ошибочен - оставляем INFO)
        if main.log_level then
            current_level = LOG_LEVELS[main.log_level:upper()] or LOG_LEVELS.INFO
        end

        -- Читаем флаги
        if main.log_commands == "1" then log_commands_enabled = true end
        if main.enable_debug == "1" then
            console_debug_enabled = true
            current_level = LOG_LEVELS.DEBUG -- Автоматически понижаем уровень для дебага
        end
    end
    config_initialized = true
end

-- Публичная функция для ручного переопределения уровня (если нужно)
function M.init(level)
    init_config()
    if level then
        current_level = LOG_LEVELS[level:upper()] or current_level
    end
end

function M.debug(msg)
    init_config()
    M._log(LOG_LEVELS.DEBUG, "DEBUG", msg)

    -- Выводим в консоль желтым цветом для удобной "живой" отладки
    if console_debug_enabled then
        print("\27[33m[DEBUG] " .. tostring(msg) .. "\27[0m")
    end
end

function M.info(msg) init_config(); M._log(LOG_LEVELS.INFO, "INFO", msg) end
function M.warn(msg) init_config(); M._log(LOG_LEVELS.WARN, "WARN", msg) end
function M.error(msg) init_config(); M._log(LOG_LEVELS.ERROR, "ERROR", msg) end
function M.fatal(msg) init_config(); M._log(LOG_LEVELS.FATAL, "FATAL", msg) end

function M._log(level, level_str, msg)
    if level < current_level then return end

    local timestamp = os.date("%Y-%m-%d %H:%M:%S")
    local log_line = string.format("[%s] [%s] %s\n", timestamp, level_str, msg)

    -- Пишем в файл
    local f = io.open(log_file, "a")
    if f then
        f:write(log_line)
        f:close()
    end
end

function M.log_command_entry(params)
    init_config()
    if not log_commands_enabled then return end

    local timestamp = os.date("%Y-%m-%d %H:%M:%S")
    local cmd_line = params.raw or "unknown"
    local log_line = string.format("[%s] CMD: %s\n", timestamp, cmd_line)

    local f = io.open(cmd_log_file, "a")
    if f then
        f:write(log_line)
        f:close()
    end
end

function M.log_command_result(params, result)
    init_config()
    if not log_commands_enabled then return end

    local timestamp = os.date("%Y-%m-%d %H:%M:%S")
    local status = result.status or "unknown"
    local message = result.message or ""

    local log_line = string.format("[%s] RESULT: %s - %s\n", timestamp, status, message)

    local f = io.open(cmd_log_file, "a")
    if f then
        f:write(log_line)
        f:close()
    end

    if status == "error" then
        M._log(LOG_LEVELS.ERROR, "ERROR", "Command failed: " .. message)
    else
        M._log(LOG_LEVELS.INFO, "INFO", "Command succeeded: " .. message)
    end
end

return M