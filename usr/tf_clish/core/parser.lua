local M = {}

function M.parse_args(raw_args)
    local params = {
        raw = table.concat(raw_args, " ")
    }

    for _, arg_str in ipairs(raw_args) do
        -- Очищаем от возможных кавычек
        arg_str = arg_str:gsub('^"', ''):gsub('"$', '')
        arg_str = arg_str:gsub("^'", ''):gsub("'$", '')

        -- Ищем key=value
        local key, value = arg_str:match("^([%w_]+)=(.+)$")
        if key and value then
            params[key] = value
        end
    end

    return params
end

function M.parse_port_range(port_str)
    local result = {}

    if port_str == "all" then
        result[1] = 1
        result[2] = 10
        result[3] = "all"
        return result
    end

    for value in port_str:gmatch("[^-]+") do
        value = tonumber(value)
        table.insert(result, value)
    end

    if #result == 1 then
        result[2] = result[1]
        result[3] = "once"
    elseif #result == 2 then
        result[3] = "range"
    end

    return result
end

function M.parse_vlan_id(vlan_str)
    local result = {}

    for value in vlan_str:gmatch("[^-]+") do
        value = tonumber(value)
        table.insert(result, value)
    end

    if #result == 1 then
        result[2] = result[1]
        result[3] = "once"
    elseif #result == 2 then
        result[3] = "range"
    end

    return result
end

return M