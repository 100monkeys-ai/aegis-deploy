#!/usr/bin/env bash
# aegis-architecture ITEM-325: the stack publishes nothing beyond this host
# but the edge's 80 and 443, and never deploys with the example passwords.
set -euo pipefail
TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$TEST_DIR/.."
LIB="$ROOT/scripts/lib/env-secrets.sh"
PASS=0
FAIL=0
run_test() {
    local name="$1"; shift
    if "$@"; then echo "  PASS: $name"; PASS=$((PASS + 1))
    else echo "  FAIL: $name"; FAIL=$((FAIL + 1)); fi
}

# Every hostPort but 80 and 443 is followed by hostIP: 127.0.0.1.
test_ports_are_loopback() {
    local bad
    bad=$(awk '
        /^ +hostPort: / { port = $2; file = FILENAME; line = FNR; pending = 1; next }
        pending { if (!($1 == "hostIP:" && $2 == "127.0.0.1") && port != 80 && port != 443) print file ":" line " hostPort " port; pending = 0 }
        END { }
    ' "$ROOT"/podman/pods/*/pod-*.yaml)
    [[ -z "$bad" ]] || { echo "$bad" >&2; return 1; }
}

test_example_passwords_are_refused() {
    [[ -f "$LIB" ]] || return 1
    (source "$LIB"; POSTGRES_PASSWORD=aegis GRAFANA_ADMIN_PASSWORD=x; export POSTGRES_PASSWORD GRAFANA_ADMIN_PASSWORD; ! refuse_default_passwords 2>/dev/null) &&
    (source "$LIB"; POSTGRES_PASSWORD=x GRAFANA_ADMIN_PASSWORD=changeme; ! refuse_default_passwords 2>/dev/null) &&
    (source "$LIB"; POSTGRES_PASSWORD="" GRAFANA_ADMIN_PASSWORD=x; ! refuse_default_passwords 2>/dev/null)
}

test_random_passwords_and_the_override_pass() {
    [[ -f "$LIB" ]] || return 1
    (source "$LIB"; POSTGRES_PASSWORD=$(random_password) GRAFANA_ADMIN_PASSWORD=$(random_password); refuse_default_passwords) &&
    (source "$LIB"; POSTGRES_PASSWORD=aegis GRAFANA_ADMIN_PASSWORD=changeme AEGIS_ACCEPT_DEFAULT_PASSWORDS=1; refuse_default_passwords)
}

test_setup_replaces_the_example_passwords() {
    [[ -f "$LIB" ]] || return 1
    local env
    env=$(mktemp)
    cp "$ROOT/.env.example" "$env"
    (source "$LIB"; generate_env_passwords "$env")
    ! grep -qx 'POSTGRES_PASSWORD=aegis' "$env" &&
    ! grep -qx 'GRAFANA_ADMIN_PASSWORD=changeme' "$env" &&
    grep -qE '^POSTGRES_PASSWORD=[0-9a-f]{48}$' "$env" &&
    grep -qE '^GRAFANA_ADMIN_PASSWORD=[0-9a-f]{48}$' "$env" &&
    grep -qx 'POSTGRES_USER=aegis' "$env"
    local ok=$?
    rm -f "$env"
    return $ok
}

test_deploy_refuses_before_anything() {
    grep -q 'refuse_default_passwords || exit 1' "$ROOT/scripts/deploy.sh"
}

echo "Running deploy-exposure tests..."
run_test "published ports are loopback but the edge's" test_ports_are_loopback
run_test "the example passwords are refused" test_example_passwords_are_refused
run_test "random passwords and the override pass" test_random_passwords_and_the_override_pass
run_test "setup replaces the example passwords" test_setup_replaces_the_example_passwords
run_test "deploy.sh refuses before deploying" test_deploy_refuses_before_anything
echo ""; echo "Results: $PASS passed, $FAIL failed"
[[ "$FAIL" -eq 0 ]]
