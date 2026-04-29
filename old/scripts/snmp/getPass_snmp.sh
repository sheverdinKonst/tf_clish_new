#!/bin/bash

#echo "Enter user ${9} password:"
#read -s  password


#/etc/tf_clish/scripts/snmp/config_snmp.lua ${1} "${password}"

get_password() {
    local prompt="$1"
    local password
    echo -n "$prompt" >&2
    stty -echo
    IFS= read -r password
    stty echo
    echo >&2
    echo -n "$password"
}
