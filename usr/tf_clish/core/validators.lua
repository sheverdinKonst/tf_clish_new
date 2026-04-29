local Validator = {}

function Validator:new()
    local obj = {}
    setmetatable(obj, self)
    self.__index = self
    return obj
end

function Validator:is_valid_ip(ip)
    if not ip or type(ip) ~= "string" then
        return false
    end

    local parts = {}
    for part in ip:gmatch("%d+") do
        table.insert(parts, tonumber(part))
    end

    if #parts ~= 4 then
        return false
    end

    for _, part in ipairs(parts) do
        if part < 0 or part > 255 then
            return false
        end
    end

    return true
end

function Validator:parse_ip_mask(value)
    if not value then
        return "error", nil
    end

    -- Проверка формата /24
    if value:match("^/%d+$") then
        local mask = tonumber(value:sub(2))
        if mask and mask >= 0 and mask <= 32 then
            return "mask", mask
        end
    end

    -- Проверка формата IP
    if self:is_valid_ip(value) then
        return "ip", value
    end

    return "error", nil
end

function Validator:is_valid_vlan_id(vlan_id)
    local num = tonumber(vlan_id)
    return num and num >= 1 and num <= 4094
end

function Validator:is_valid_port(port)
    local num = tonumber(port)
    return num and num >= 1 and num <= 10
end

function Validator:is_valid_string(str, options)
    if not str then return false end

    options = options or {}
    local max_length = options.max_length or 64

    if #str > max_length then
        return false
    end

    return true
end

return Validator:new()