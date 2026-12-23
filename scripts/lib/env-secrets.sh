#!/usr/bin/env bash
# Passwords a deployment must not run with (aegis-architecture ITEM-325):
# the example values .env.example ships, and none at all.

# NAME=example-value of each password .env.example ships.
AEGIS_EXAMPLE_PASSWORDS=("POSTGRES_PASSWORD=aegis" "GRAFANA_ADMIN_PASSWORD=changeme")

# A random password: 48 hex characters, safe in a connection URL.
random_password() {
    od -An -N24 -tx1 /dev/urandom | tr -d ' \n'
}

# Return 1, with a sentence on stderr, when a password is empty or still its
# example value. AEGIS_ACCEPT_DEFAULT_PASSWORDS=1 deploys anyway, for a
# throwaway stack on this machine only.
refuse_default_passwords() {
    [[ "${AEGIS_ACCEPT_DEFAULT_PASSWORDS:-}" == "1" ]] && return 0
    local pair name example value bad=()
    for pair in "${AEGIS_EXAMPLE_PASSWORDS[@]}"; do
        name=${pair%%=*}
        example=${pair#*=}
        value=${!name:-}
        if [[ -z "$value" || "$value" == "$example" ]]; then
            bad+=("$name")
        fi
    done
    if [[ ${#bad[@]} -gt 0 ]]; then
        echo "ERROR: ${bad[*]} is empty or still the .env.example value. Set a random one in .env (for example: od -An -N24 -tx1 /dev/urandom | tr -d ' \\n'). A database that already exists keeps its password: change it first in psql (ALTER ROLE <user> PASSWORD '<new>'), then in .env. For a throwaway stack on this machine only, AEGIS_ACCEPT_DEFAULT_PASSWORDS=1 deploys anyway." >&2
        return 1
    fi
}

# Replace each example password in FILE with a random one.
generate_env_passwords() {
    local file=$1 pair name example tmp
    for pair in "${AEGIS_EXAMPLE_PASSWORDS[@]}"; do
        name=${pair%%=*}
        example=${pair#*=}
        tmp=$(mktemp)
        awk -v line="${name}=${example}" -v repl="${name}=$(random_password)" \
            '$0 == line { print repl; next } { print }' "$file" >"$tmp"
        cat "$tmp" >"$file"
        rm -f "$tmp"
    done
}
