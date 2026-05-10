local parser = {}
local validators = require("core.validators")
local printer = require("core.printer")
local logger = require("core.logger")

local function tokenize(input)
    local tokens = {}
    for word in input:gmatch("%S+") do table.insert(tokens, word) end
    return tokens
end

local function find_subcommand(node, token)
    if not node.subcommands then return nil, nil end
    if node.subcommands[token] then return node.subcommands[token], token end
    for key, subnode in pairs(node.subcommands) do
        if subnode.alias and subnode.alias == token then return subnode, key end
    end
    return nil, nil
end

-- Генерация подсказок (TAB)
function parser.get_completions(cmd_tree, input, user_role)
    local tokens = tokenize(input)
    if input:sub(-1) == " " then table.insert(tokens, "") end

    local current_node = cmd_tree
    local value_satisfied = true -- Флаг состояния

    for i = 1, #tokens - 1 do
        local token = tokens[i]
        if current_node.access == "admin" and user_role ~= "admin" then return {} end

        local found_node = find_subcommand(current_node, token)
        if found_node then
            current_node = found_node
            value_satisfied = (current_node.type == nil)
        elseif current_node.type and not value_satisfied then
            value_satisfied = true
            if current_node.next then
                if type(current_node.next) == "table" then
                    current_node = current_node.next
                    value_satisfied = (current_node.type == nil)
                else return {} end
            end
        else return {} end
    end

    local last_token = tokens[#tokens] or ""
    local suggestions = {}

    -- Подсказки подкоманд (action, state) только если значение удовлетворено
    if value_satisfied and current_node and current_node.subcommands then
        for key, node in pairs(current_node.subcommands) do
            if not node.access or node.access == user_role or user_role == "admin" then
                if key:sub(1, #last_token) == last_token then
                    table.insert(suggestions, input:sub(1, #input - #last_token) .. key)
                end
            end
        end
    end

    -- Динамические подсказки (например, имена интерфейсов)
    if not value_satisfied and current_node and current_node.dynamic_hints then
        local hints = current_node.dynamic_hints()
        if hints then
            for _, val in ipairs(hints) do
                if tostring(val):sub(1, #last_token) == last_token then
                    table.insert(suggestions, input:sub(1, #input - #last_token) .. tostring(val))
                end
            end
        end
    end

    -- Подсказки перечислений (enum)
    if not value_satisfied and current_node and current_node.type == "enum" and current_node.values then
        for _, val in ipairs(current_node.values) do
            if val:sub(1, #last_token) == last_token then
                table.insert(suggestions, input:sub(1, #input - #last_token) .. val)
            end
        end
    end

    return suggestions
end

-- Главный исполнитель
function parser.execute(cmd_tree, input, user_role)
    local tokens = tokenize(input)
    if #tokens == 0 then return true end

    logger.debug("=== START PARSING: '" .. input .. "' ===")
    local current_node = cmd_tree
    local context = {}
    local value_satisfied = true

    for i = 1, #tokens do
        local token = tokens[i]
        logger.debug("Token [" .. i .. "]: '" .. token .. "' | Current Node: " .. tostring(current_node.name or "root"))

        if token == "?" then
            printer.info("Справка по доступным параметрам:")
            if current_node.subcommands then
                for k, v in pairs(current_node.subcommands) do
                    printer.info(string.format("  %-15s - %s", k, v.help or "Без описания"))
                end
            elseif current_node.type then
                printer.info(string.format("  Ожидается ввод: <%s>", current_node.name or current_node.type))
            end

            if current_node.dynamic_hints then
                 printer.info("  (Доступны динамические подсказки)")
            end
            return true
        end

        if current_node.access == "admin" and user_role ~= "admin" then
            return false, "Отказано в доступе. Требуются права admin."
        end

        local found_node, original_key = find_subcommand(current_node, token)

        if found_node then
            logger.debug(" -> Found Subcommand: " .. original_key)
            current_node = found_node
            context[original_key] = true
            value_satisfied = (current_node.type == nil)

        elseif current_node.type and not value_satisfied then
            logger.debug(" -> Processing Value for type: " .. current_node.type)
            if current_node.type == "enum" then
                local valid_enum = false
                for _, v in ipairs(current_node.values) do
                    if v == token then valid_enum = true; break end
                end
                if not valid_enum then return false, "Недопустимое значение: " .. token end
                context[current_node.name or "value"] = token
            else
                local is_valid, result_or_err = validators.check(token, current_node.type)
                if not is_valid then
                    logger.debug(" -> Validation Failed: " .. tostring(result_or_err))
                    return false, result_or_err
                end
                context[current_node.name or "value"] = result_or_err
            end

            value_satisfied = true

            if current_node.next then
                if type(current_node.next) == "function" then
                    current_node = current_node.next(context)
                else
                    current_node = current_node.next
                end
                value_satisfied = (current_node.type == nil)
            end

        else
            logger.debug(" -> SYNTAX ERROR. Token doesn't match subcommand or value.")
            return false, "Синтаксическая ошибка. Неизвестный параметр: " .. token
        end
    end

    if not value_satisfied then
        logger.debug(" -> ERROR: Command ended abruptly, value expected.")
        return false, "Ожидается значение для параметра."
    end

    if current_node and current_node.handler then
        logger.debug(" -> Reached end of command. Calling Handler.")
        context.__root_schema = cmd_tree
        return current_node.handler(context)
    end

    logger.debug(" -> ERROR: Command incomplete (no handler).")
    return false, "Команда не завершена."
end

return parser