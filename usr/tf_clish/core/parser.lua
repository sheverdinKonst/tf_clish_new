local parser = {}
local validators = require("core.validators")
local printer = require("core.printer")

-- Токенизатор
local function tokenize(input)
    local tokens = {}
    for word in input:gmatch("%S+") do
        table.insert(tokens, word)
    end
    return tokens
end

-- Поиск с учетом алиасов (русский язык)
local function find_subcommand(node, token)
    if not node.subcommands then return nil, nil end
    if node.subcommands[token] then return node.subcommands[token], token end

    for key, subnode in pairs(node.subcommands) do
        if subnode.alias and subnode.alias == token then
            return subnode, key
        end
    end
    return nil, nil
end

-- Генерация подсказок (TAB)
function parser.get_completions(cmd_tree, input, user_role)
    local tokens = tokenize(input)
    if input:sub(-1) == " " then table.insert(tokens, "") end

    local current_node = cmd_tree

    for i = 1, #tokens - 1 do
        local token = tokens[i]

        if current_node.access == "admin" and user_role ~= "admin" then return {} end

        local found_node = find_subcommand(current_node, token)
        if found_node then
            current_node = found_node
        elseif current_node.type then
            -- Если у ноды со значением есть функция next, мы не можем
            -- предсказать структуру без контекста, поэтому для TAB
            -- идем либо в next (если это таблица), либо в subcommands
            if type(current_node.next) == "table" then
                current_node = current_node.next
            else
                current_node = current_node.subcommands
            end
            if not current_node then return {} end
        else
            return {}
        end
    end

    local last_token = tokens[#tokens] or ""
    local suggestions = {}

    if current_node and current_node.subcommands then
        for key, node in pairs(current_node.subcommands) do
            if not node.access or node.access == user_role or user_role == "admin" then
                if key:sub(1, #last_token) == last_token then
                    table.insert(suggestions, input:sub(1, #input - #last_token) .. key)
                end
            end
        end
    end

    if current_node and current_node.type == "enum" and current_node.values then
        for _, val in ipairs(current_node.values) do
            if val:sub(1, #last_token) == last_token then
                table.insert(suggestions, input:sub(1, #input - #last_token) .. val)
            end
        end
    end

    return suggestions
end

-- Главный исполнитель (Динамический парсер)
function parser.execute(cmd_tree, input, user_role)
    local tokens = tokenize(input)
    if #tokens == 0 then return true end

    local current_node = cmd_tree
    local context = {}

    for i = 1, #tokens do
        local token = tokens[i]

        if token == "?" then
            printer.info("Справка по доступным параметрам:")
            if current_node.subcommands then
                for k, v in pairs(current_node.subcommands) do
                    printer.info(string.format("  %-15s - %s", k, v.help or "Без описания"))
                end
            elseif current_node.type then
                printer.info(string.format("  Ожидается ввод: <%s>", current_node.name or current_node.type))
            end
            return true -- Прерываем выполнение команды, так как это просто запрос справки
        end

        -- Проверка прав доступа
        if current_node.access == "admin" and user_role ~= "admin" then
            return false, "Отказано в доступе. Требуются права admin."
        end

        local found_node, original_key = find_subcommand(current_node, token)

        if found_node then
            -- Токен - это команда (например "network" или "vlan")
            current_node = found_node
            context[original_key] = true

        elseif current_node.type then
            -- Токен - это значение (например "1" или "tagged")
            if current_node.type == "enum" then
                local valid_enum = false
                for _, v in ipairs(current_node.values) do
                    if v == token then valid_enum = true; break end
                end
                if not valid_enum then return false, "Недопустимое значение: " .. token end
                context[current_node.name or "value"] = token
            else
                local is_valid, result_or_err = validators.check(token, current_node.type)
                if not is_valid then return false, result_or_err end
                context[current_node.name or "value"] = result_or_err
            end

            -- ДИНАМИЧЕСКИЙ ШАГ ВПЕРЕД
            if current_node.next then
                if type(current_node.next) == "function" then
                    -- Динамическая генерация ветки дерева
                    current_node = current_node.next(context)
                else
                    current_node = current_node.next
                end
            else
                -- Если next нет, мы просто остаемся на текущем узле.
                -- Старой строки переназначения здесь больше НЕТ.
            end

        else
            return false, "Синтаксическая ошибка. Неизвестный параметр: " .. token
        end
    end

    -- Конец строки. Проверяем, есть ли у текущего узла бизнес-логика.
    if current_node and current_node.handler then
        context.__root_schema = cmd_tree
        return current_node.handler(context)
    end

    return false, "Команда не завершена."
end

return parser