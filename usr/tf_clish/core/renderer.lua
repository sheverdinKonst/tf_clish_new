local M = {}

function M.render_config(result)
    if result.status == "error" then
        M.error(result.message)
    elseif result.status == "success" then
        M.success(result.message)
        if result.warning then
            M.warning(result.warning)
        end
    end
end

function M.render_show(result)
    if result.status == "error" then
        M.error(result.message)
        return
    end

    if result.data then
        if result.format == "table" then
            M.print_table(result.data, result.headers, result.title)
        elseif result.format == "list" then
            M.print_list(result.data, result.title)
        else
            M.print_key_value(result.data)
        end
    end

    if result.message then
        print(result.message)
    end
end

function M.print_table(data, headers, title)
    if not data or #data == 0 then
        print("No data to display")
        return
    end

    if title then
        print("\n" .. title)
        print(string.rep("=", #title))
    end

    -- Определяем заголовки если не переданы
    if not headers then
        headers = {}
        for k, _ in pairs(data[1]) do
            table.insert(headers, k)
        end
        table.sort(headers)
    end

    -- Определяем ширину колонок
    local widths = {}
    for _, h in ipairs(headers) do
        widths[h] = #tostring(h)
    end

    for _, row in ipairs(data) do
        for _, h in ipairs(headers) do
            local val = tostring(row[h] or "")
            widths[h] = math.max(widths[h], #val)
        end
    end

    -- Печать заголовка
    local header_line = ""
    local separator = ""
    for _, h in ipairs(headers) do
        header_line = header_line .. string.format("%-" .. (widths[h] + 2) .. "s", h:upper())
        separator = separator .. string.rep("-", widths[h] + 2)
    end
    print(header_line)
    print(separator)

    -- Печать данных
    for _, row in ipairs(data) do
        local line = ""
        for _, h in ipairs(headers) do
            local val = tostring(row[h] or "")
            line = line .. string.format("%-" .. (widths[h] + 2) .. "s", val)
        end
        print(line)
    end
end

function M.print_list(data, title)
    if title then
        print("\n" .. title .. ":")
    end

    if type(data) == "table" then
        for i, item in ipairs(data) do
            print(string.format("  %d. %s", i, tostring(item)))
        end
    end
end

function M.print_key_value(data, indent)
    indent = indent or 0
    local prefix = string.rep("  ", indent)

    for k, v in pairs(data) do
        if type(v) == "table" then
            print(prefix .. k .. ":")
            M.print_key_value(v, indent + 1)
        else
            print(prefix .. string.format("%-20s: %s", k, tostring(v)))
        end
    end
end

function M.success(msg)
    print("SUCCESS: " .. msg)
end

function M.error(msg)
    io.stderr:write("ERROR: " .. msg .. "\n")
end

function M.warning(msg)
    print("WARNING: " .. msg)
end

return M