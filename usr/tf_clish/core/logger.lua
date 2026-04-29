local M = {}

local LOG_LEVELS = {
    DEBUG = 1,
    INFO = 2,
    WARN = 3,
    ERROR = 4,
    FATAL = 5
}

local current_level = LOG_LEVELS.INFO
local log_file = "/var/log/tf_clish.log"
local cmd_log_file = "/var/log/tf_clish_commands.log"

function M.init(level)
    if level then
        current_level = LOG_LEVELS[level:upper()] or LOG_LEVELS.INFO
    end
end

function M.debug(msg) M._log(LOG_LEVELS.DEBUG, "DEBUG", msg) end
function M.info(msg) M._log(LOG_LEVELS.INFO, "INFO", msg) end
function M.warn(msg) M._log(LOG_LEVELS.WARN, "WARN", msg) end
function M.error(msg) M._log(LOG_LEVELS.ERROR, "ERROR", msg) end
function M.fatal(msg) M._log(LOG_LEVELS.FATAL, "FATAL", msg) end

function M._log(level, level_str, msg)
    if level < current_level then
        return
    end

    local timestamp = os.date("%Y-%m-%d %H:%M:%S")
    local log_line = string.format("[%s] [%s] %s\n", timestamp, level_str, msg)

    -- В файл
    local f = io.open(log_file, "a")
    if f then
        f:write(log_line)
        f:close()
    end
end

function M.log_command_entry(params)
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
        M.error("Command failed: " .. message)
    else
        M.info("Command succeeded: " .. message)
    end
end

return M