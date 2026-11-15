#!/bin/sh
# Make a user the default user of an Ubuntu WSL distribution. setup.cmd runs it as root, the script
# read from standard input:
#     wsl -d Ubuntu -u root -e sh -s -- apply sysadm00 < default_user.sh
#     wsl -d Ubuntu -u root -e sh -s -- check sysadm00 < default_user.sh
# apply creates the user with a home and bash when it is missing, adds it to the groups Ubuntu gives the
# first user it creates (adm, cdrom, sudo, dip, plugdev, from the wsl-setup script of Ubuntu) and to docker,
# the group of the Docker Desktop socket, and writes default=<user> in the [user] section of /etc/wsl.conf.
# A second run changes nothing. check exits 0 only when all of it holds; apply ends with check.
# WSL_CONF overrides /etc/wsl.conf for a test.
set -u

MODE="${1:-}"
USER_NAME="${2:-}"
USER_GROUPS="adm,cdrom,sudo,dip,plugdev,docker"
WSL_CONF="${WSL_CONF:-/etc/wsl.conf}"

# The value of default= in the [user] section of wsl.conf, empty when there is none.
current_default() {
    if [ ! -f "$WSL_CONF" ]; then
        return 0
    fi
    awk '
        /^[[:space:]]*\[/ { section = $0; gsub(/[[:space:]]/, "", section); next }
        section == "[user]" && /^[[:space:]]*default[[:space:]]*=/ {
            value = $0
            sub(/^[^=]*=[[:space:]]*/, "", value)
            sub(/[[:space:]]*$/, "", value)
            print value
            exit
        }
    ' "$WSL_CONF"
}

# Write default=<user> as the only default= of the [user] section, adding the section when it is missing.
set_default() {
    tmp="$(mktemp)" || return 1
    if [ -f "$WSL_CONF" ] && grep -q '^[[:space:]]*\[user\][[:space:]]*$' "$WSL_CONF"; then
        awk -v user="$USER_NAME" '
            /^[[:space:]]*\[/ {
                section = $0
                gsub(/[[:space:]]/, "", section)
                print
                if (section == "[user]") print "default=" user
                next
            }
            section == "[user]" && /^[[:space:]]*default[[:space:]]*=/ { next }
            { print }
        ' "$WSL_CONF" > "$tmp" || { rm -f "$tmp"; return 1; }
    else
        if [ -f "$WSL_CONF" ]; then
            cat "$WSL_CONF" > "$tmp" || { rm -f "$tmp"; return 1; }
        fi
        printf '\n[user]\ndefault=%s\n' "$USER_NAME" >> "$tmp" || { rm -f "$tmp"; return 1; }
    fi
    # cat keeps the owner and the mode of wsl.conf, which mv would replace
    cat "$tmp" > "$WSL_CONF" || { rm -f "$tmp"; return 1; }
    rm -f "$tmp"
    return 0
}

check() {
    if ! id -u "$USER_NAME" >/dev/null 2>&1; then
        echo "check: user $USER_NAME missing"
        return 1
    fi
    member_of=" $(id -nG "$USER_NAME") "
    old_ifs="$IFS"
    IFS=","
    for group in $USER_GROUPS; do
        case "$member_of" in
            *" $group "*) ;;
            *) IFS="$old_ifs"; echo "check: $USER_NAME is not in the group $group"; return 1 ;;
        esac
    done
    IFS="$old_ifs"
    default_user="$(current_default)"
    if [ "$default_user" != "$USER_NAME" ]; then
        echo "check: the default user in $WSL_CONF is '$default_user', not $USER_NAME"
        return 1
    fi
    echo "check: $USER_NAME exists, is in $USER_GROUPS and is the default user"
    return 0
}

apply() {
    groupadd -f docker || { echo "apply: groupadd docker failed"; return 1; }
    if ! id -u "$USER_NAME" >/dev/null 2>&1; then
        useradd --create-home --shell /bin/bash "$USER_NAME" || { echo "apply: useradd $USER_NAME failed"; return 1; }
        echo "apply: user $USER_NAME created"
    fi
    usermod -aG "$USER_GROUPS" "$USER_NAME" || { echo "apply: usermod $USER_NAME failed"; return 1; }
    if [ "$(current_default)" != "$USER_NAME" ]; then
        set_default || { echo "apply: cannot write $WSL_CONF"; return 1; }
        echo "apply: default user set to $USER_NAME in $WSL_CONF"
    fi
    return 0
}

if [ -z "$USER_NAME" ]; then
    echo "usage: sh -s -- apply|check <user> < default_user.sh"
    exit 2
fi
case "$MODE" in
    apply) apply && check; exit $? ;;
    check) check; exit $? ;;
    *) echo "usage: sh -s -- apply|check <user> < default_user.sh"; exit 2 ;;
esac
