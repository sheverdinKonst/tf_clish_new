local parser = {}
local validators = require("core.validators")

-- Простейший токенизатор (разбивает строку на слова с учетом кавычек)
local function tokenize(input)
    local tokens = {}
    for word in input:gmatch("%S+") do
        table.insert(tokens, word)
    end
    return tokens
end

-- Вспомогательная функция для поиска узла по ключу ИЛИ алиасу
local function find_subcommand(node, token)
    if not node.subcommands then return nil, nil end

    -- Прямое совпадение ключа (например, "network")
    if node.subcommands[token] then
        return node.subcommands[token], token
    end

    -- Поиск по алиасу (например, "сеть")
    for key, subnode in pairs(node.subcommands) do
        if subnode.alias and subnode.alias == token then
            return subnode, key -- Возвращаем найденный узел и его ОРИГИНАЛЬНЫЙ ключ
        end
    end
    return nil, nil
end

-- Функция генерации подсказок (для linenoise по нажатию TAB)
function parser.get_completions(cmd_tree, input, user_role)
    local tokens = tokenize(input)
    -- Если в конце пробел, значит пользователь ждет следующее слово
    if input:sub(-1) == " " then table.insert(tokens, "") end

    local current_node = cmd_tree

    -- Спускаемся по дереву согласно введенным токенам
    for i = 1, #tokens - 1 do
        local token = tokens[i]

        -- Проверка прав доступа: если ветка admin, а юзер нет - тупик
        if current_node.access == "admin" and user_role ~= "admin" then return {} end

        if current_node.subcommands and current_node.subcommands[token] then
            current_node = current_node.subcommands[token]
        elseif current_node.type then
            -- Если это тип (например, vlan_id), пропускаем токен и идем дальше
            current_node = current_node.next or current_node.subcommands
            if not current_node then return {} end
        else
            return {} -- Неизвестная команда
        end
    end

    -- Подбираем варианты для последнего введенного куска
    local last_token = tokens[#tokens] or ""
    local suggestions = {}

    if current_node and current_node.subcommands then
        for key, node in pairs(current_node.subcommands) do
            -- Проверяем права перед тем, как подсказывать команду
            if not node.access or node.access == user_role or user_role == "admin" then
                if key:sub(1, #last_token) == last_token then
                    table.insert(suggestions, input:sub(1, #input - #last_token) .. key)
                end
            end
        end
    end

    -- Подсказки для enum значений
    if current_node and current_node.type == "enum" and current_node.values then
        for _, val in ipairs(current_node.values) do
            if val:sub(1, #last_token) == last_token then
                table.insert(suggestions, input:sub(1, #input - #last_token) .. val)
            end
        end
    end

    return suggestions
end

-- Функция выполнения команды (по нажатию Enter или через флаг -c)
function parser.execute(cmd_tree, input, user_role)
    local tokens = tokenize(input)
    if #tokens == 0 then return true end -- Пустая строка

    for i = 1, #tokens do
        local token = tokens[i]

        if current_node.access == "admin" and user_role ~= "admin" then
            return false, "Отказано в доступе. Требуются права admin."
        end

        -- Используем новую функцию поиска
        local found_node, original_key = find_subcommand(current_node, token)

        if found_node then
            current_node = found_node
            context[original_key] = true -- Сохраняем оригинальный ключ в контекст, даже если ввели алиас
        elseif current_node.type then
            -- Это значение (например, номер порта). Проверяем его валидатором!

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

            -- === ВОТ ОН: ДИНАМИЧЕСКИЙ ПАРСЕР И ПРАВИЛЬНЫЙ ШАГ ===
            if current_node.next then
                if type(current_node.next) == "function" then
                    -- Если next - это функция, выполняем её на лету, передавая то, что юзер уже ввел!
                    current_node = current_node.next(context)
                else
                    current_node = current_node.next
                end
            else
                -- Если next нет (это конечный узел с параметром, как vlan_id),
                -- мы ОСТАЕМСЯ на нем. Тогда в конце строки сработает его handler!
            end

        else
            return false, "Синтаксическая ошибка. Неизвестный параметр: " .. token
        end

    end
    return true, "Команда распознана  " .. input
end

function parser.execute(cmd_tree, input, user_role)
    local tokens = tokenize(input)
    if #tokens == 0 then return true end

    local current_node = cmd_tree
    local context = {} -- Сюда мы будем складывать распарсенные (и проверенные!) значения

    for i = 1, #tokens do
        local token = tokens[i]

        -- Проверка прав доступа
        if current_node.access == "admin" and user_role ~= "admin" then
            return false, "Отказано в доступе. Требуются права admin."
        end

        if current_node.subcommands and current_node.subcommands[token] then
            -- Это ключевое слово (например, 'network' или 'vlan')
            current_node = current_node.subcommands[token]
            context[token] = true
        elseif current_node.type then
            -- Это значение (например, номер порта). Проверяем его валидатором!

            -- Если тип enum, проверяем, есть ли значение в списке
            if current_node.type == "enum" then
                local valid_enum = false
                for _, v in ipairs(current_node.values) do
                    if v == token then valid_enum = true; break end
                end
                if not valid_enum then return false, "Недопустимое значение: " .. token end
                context[current_node.name or "value"] = token
            else
                -- Иначе вызываем умный валидатор
                local is_valid, result_or_err = validators.check(token, current_node.type)
                if not is_valid then
                    return false, result_or_err -- Возвращаем ошибку валидатора (красный текст)
                end
                -- Сохраняем распарсенные данные в контекст (например, массив портов)
                context[current_node.name or "value"] = result_or_err
            end

            -- Идем дальше по дереву
            current_node = current_node.next or current_node.subcommands
        else
            return false, "Синтаксическая ошибка. Неизвестный параметр: " .. token
        end
    end

    -- Если мы дошли до конца и у ноды есть обработчик - вызываем его!
    if current_node and current_node.handler then
        -- Вызываем бизнес-логику и передаем ей контекст с проверенными данными
        return current_node.handler(context)
    end

    return false, "Команда не завершена."
end

return parser