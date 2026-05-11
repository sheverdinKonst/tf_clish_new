local handler = require("modules.vlan.handler")

local function get_vlan_hints(include_all)
    local ubus = require("core.ubus_client")
    local net = ubus.call("uci", "get", { config = "network" })
    local hints = {}

    if include_all then table.insert(hints, "all") end

    if net and net.values then
        for _, sec in pairs(net.values) do
            if sec[".type"] == "bridge-vlan" and sec.vlan then
                table.insert(hints, sec.vlan)
            end
        end
    end
    return hints
end

-- Переиспользуемый узел для портов
local port_node = {
    type = "PORT_NUM_LIST",
    name = "ports",
    help = "Список портов (например: 1,3-5)",
    handler = handler.config_action
}

-- Общие узлы тегирования для add и edit
local tag_node_add_edit = {
    subcommands = {
        untagged   = { help = "Нетегированные порты (Access)", subcommands = { ports = port_node } },
        tagged     = { help = "Тегированные порты (Trunk)", subcommands = { ports = port_node } },
        not_member = { help = "Исключить порты из VLAN", subcommands = { ports = port_node } }
    }
}

return {
    help = "VLAN configure and show status",
    subcommands = {
        config = {
            access = "admin",
            help = "Configure VLAN parameters",
            subcommands = {

                -- === СОСЕД 1: НАСТРОЙКА САМОГО VLAN ===
                vlanid = {
                    type = "VLAN_ID_LIST",
                    name = "vlan_ids",
                    help = "Set VLAN ID (e.g. 10, 20-30)",
                    dynamic_hints = function() return get_vlan_hints(false) end,

                    subcommands = {
                        action = {
                            help = "Действие с VLAN",
                            subcommands = {
                                add = {
                                    help = "Создать VLAN или добавить порты",
                                    handler = handler.config_action,
                                    subcommands = tag_node_add_edit.subcommands
                                },
                                edit = {
                                    help = "Редактировать существующие порты VLAN",
                                    subcommands = tag_node_add_edit.subcommands
                                },
                                delete = {
                                    help = "Удалить VLAN целиком или исключить порты",
                                    handler = handler.config_action,
                                    subcommands = {
                                        not_member = { help = "Исключить порты", subcommands = { ports = port_node } }
                                    }
                                }
                            }
                        },
                        name = {
                            type = "STRING_UTF8",
                            name = "vlan_name",
                            help = "Имя/Описание VLAN",
                            handler = handler.config_name
                        },
                        state = {
                            type = "enum",
                            name = "vlan_state",
                            values = {"enable", "disable"},
                            help = "Состояние VLAN",
                            handler = handler.config_state
                        }
                    }
                },

                -- === СОСЕД 2: НАСТРОЙКА ИНТЕРФЕЙСА УПРАВЛЕНИЯ (ВЫНЕСЕНО СЮДА) ===
                mngt_vlan = {
                    help = "Управление интерфейсом L3 для этого VLAN",
                    subcommands = {
                        interface = {
                            type = "STRING_SAFE", -- Строгая защита от кириллицы!
                            name = "ifname",
                            help = "Имя интерфейса (например: Mngt)",

                            -- Динамические подсказки существующих интерфейсов
                            dynamic_hints = function()
                                local ubus = require("core.ubus_client")
                                local net = ubus.call("uci", "get", { config = "network" })
                                local hints = {}
                                if net and net.values then
                                    for sec_name, sec in pairs(net.values) do
                                        if sec[".type"] == "interface" then
                                            table.insert(hints, sec_name)
                                        end
                                    end
                                end
                                return hints
                            end,

                            subcommands = {
                                vlan_id = {
                                    type = "VLAN_ID_LIST",
                                    name = "vlan_ids",
                                    help = "ID управляющего VLAN",
                                    dynamic_hints = function() return get_vlan_hints(false) end,
                                    subcommands = {
                                        action = {
                                            help = "Действие с интерфейсом",
                                            subcommands = {
                                                add    = { help = "Создать", handler = handler.mngtVlan_handler },
                                                edit   = { help = "Изменить", handler = handler.mngtVlan_handler },
                                                delete = { help = "Удалить", handler = handler.mngtVlan_handler }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

            }
        },
        show = {
            access = "user",
            help = "Show VLAN configuration",
            subcommands = {
                configuration = {
                    subcommands = {
                        all = { handler = handler.show_configuration },
                        vlan_id = {
                            type = "VLAN_ID_LIST",
                            name = "vlan_ids",
                            dynamic_hints = function() return get_vlan_hints(true) end,
                            handler = handler.show_configuration
                        }
                    }
                }
            }
        }
    }
}