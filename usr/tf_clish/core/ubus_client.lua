local ubus_client = {}

local dkjson = require("dkjson")

-- Флаг для управления выводом отладочной информации
-- В будущем можно связать с настройками в /etc/config/tf_clish
ubus_client.debug_mode = false

local function execute_command(command, silent)
    if ubus_client.debug_mode and not silent then
        print("DEBUG ubus: Executing: " .. command)
    end

    local handle = io.popen(command .. " 2>&1")
    if not handle then
        return nil, "Failed to execute command", -1
    end

    local result = handle:read("*a")
    local success, exit_type, exit_code = handle:close()

    if not success then
        if ubus_client.debug_mode and not silent then
            print("DEBUG ubus: Command failed with exit code: " .. tostring(exit_code))
        end
        return result, "Command failed with exit code: " .. tostring(exit_code), exit_code
    end

    if ubus_client.debug_mode and not silent then
        print("DEBUG ubus: Result: '" .. tostring(result) .. "'")
    end

    return result, nil, 0
end

local function decode_json(json_str)
    if not json_str or json_str == "" then
        return nil, nil  -- Пустой ответ - не ошибка
    end

    json_str = json_str:match("^%s*(.-)%s*$")

    if json_str == "" then
        return nil, nil  -- Пустой ответ после trim - не ошибка
    end

    local obj, pos, err = dkjson.decode(json_str, 1, nil)

    if err then
        if ubus_client.debug_mode then
            print("DEBUG ubus: JSON decode error: " .. tostring(err))
            print("DEBUG ubus: JSON string: " .. json_str)
        end
        return nil, "JSON decode error: " .. tostring(err)
    end

    return obj, nil
end

function ubus_client.call(service, method, params)
    local cmd = "ubus call " .. service .. " " .. method

    if params then
        local json_str = dkjson.encode(params)
        cmd = cmd .. " '" .. json_str .. "'"
    end

    local result, err, exit_code = execute_command(cmd)
    if err and exit_code ~= 0 then
        return nil, err
    end

    return decode_json(result)
end

function ubus_client.network_dump()
    local cmd = "ubus call network.interface dump"

    local result, err, exit_code = execute_command(cmd)
    if err and exit_code ~= 0 then
        return nil, err
    end

    return decode_json(result)
end

function ubus_client.uci_get_all(config, section_type, section_name)
    local params = {
        config = config
    }

    if section_type then
        params.type = section_type
    end

    if section_name then
        params.section = section_name
    end

    local json_str = dkjson.encode(params)
    local cmd = "ubus call uci get '" .. json_str .. "'"

    local result, err, exit_code = execute_command(cmd)
    if err and exit_code ~= 0 then
        return nil, err
    end

    return decode_json(result)
end

function ubus_client.uci_get(config, section, option)
    local params = {
        config = config,
        section = section
    }
    if option then
        params.option = option
    end

    local json_str = dkjson.encode(params)
    local cmd = "ubus call uci get '" .. json_str .. "'"

    local result, err, exit_code = execute_command(cmd)
    if err and exit_code ~= 0 then
        return nil, err
    end

    return decode_json(result)
end

function ubus_client.uci_set(config, section, values, option_type)
    local params = {
        config = config,
        section = section,
        values = values
    }
    if option_type then
        params.type = option_type
    end

    local json_str = dkjson.encode(params)
    local cmd = "ubus call uci set '" .. json_str .. "'"

    -- Для set команд пустой ответ - это нормально (успех)
    local result, err, exit_code = execute_command(cmd, true)  -- silent mode

    if err and exit_code ~= 0 then
        if ubus_client.debug_mode then
            print("DEBUG ubus: uci_set error: " .. tostring(err))
        end
        return nil, err
    end

    if ubus_client.debug_mode then
        print("DEBUG ubus: uci_set completed successfully")
    end

    -- Если ответ не пустой, пробуем декодировать JSON
    if result and result ~= "" then
        return decode_json(result)
    end

    -- Пустой ответ = успех
    return {success = true}, nil
end

function ubus_client.uci_add(config, option_type, name)
    local params = {
        config = config,
        type = option_type
    }
    if name then
        params.name = name
    end

    return ubus_client.call("uci", "add", params)
end

function ubus_client.uci_delete(config, section, options)
    local params = {
        config = config,
        section = section
    }
    if options then
        params.options = options
    end

    local json_str = dkjson.encode(params)
    local cmd = "ubus call uci delete '" .. json_str .. "'"

    -- Для delete команд пустой ответ - это нормально
    local result, err, exit_code = execute_command(cmd, true)

    if err and exit_code ~= 0 then
        if ubus_client.debug_mode then
            print("DEBUG ubus: uci_delete error: " .. tostring(err))
        end
        return nil, err
    end

    if ubus_client.debug_mode then
        print("DEBUG ubus: uci_delete completed successfully")
    end

    if result and result ~= "" then
        return decode_json(result)
    end

    return {success = true}, nil
end

function ubus_client.uci_changes(config)
    local params = {}
    if config then
        params.config = config
    end

    local json_str = dkjson.encode(params)
    local cmd = "ubus call uci changes '" .. json_str .. "'"

    local result, err, exit_code = execute_command(cmd)

    -- Даже если команда вернула ошибку, пробуем декодировать результат
    -- потому что changes может возвращать данные даже при ошибке
    local decoded, decode_err = decode_json(result)

    return decoded, decode_err or err
end

function ubus_client.uci_commit(config)
    local params = {}
    if config then
        params.config = config
    end

    return ubus_client.call("uci", "commit", params)
end

function ubus_client.reload_config()
    return ubus_client.call("service", "reload_config", {})
end

function ubus_client.network_reload()
    if ubus_client.debug_mode then
        print("DEBUG ubus: Reloading network...")
    end

    -- Пробуем разные способы перезагрузки сети
    local cmd1 = "ubus call service network '{\"name\":\"reload\"}'"
    local result1, err1, code1 = execute_command(cmd1, true)

    if not err1 or code1 == 0 then
        if ubus_client.debug_mode then
            print("DEBUG ubus: Network reload via service succeeded")
        end
        return true, nil
    end

    -- Альтернативный способ
    local cmd2 = "/etc/init.d/network reload"
    local result2, err2, code2 = execute_command(cmd2, true)

    if not err2 or code2 == 0 then
        if ubus_client.debug_mode then
            print("DEBUG ubus: Network reload via init.d succeeded")
        end
        return true, nil
    end

    return false, "Failed to reload network"
end

return ubus_client