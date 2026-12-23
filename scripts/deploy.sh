#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"
PROFILE="${1:-development}"
PODS_DIR="$ROOT_DIR/podman/pods"

# shellcheck source=lib/systemd-user.sh
source "$SCRIPT_DIR/lib/systemd-user.sh"

# Load environment
if [[ -f "$ROOT_DIR/.env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "$ROOT_DIR/.env"
    set +a
fi

# aegis-architecture ITEM-325: no deployment with the example passwords.
# shellcheck source=lib/env-secrets.sh
source "$SCRIPT_DIR/lib/env-secrets.sh"
refuse_default_passwords || exit 1

# Load profile
PROFILE_FILE="$ROOT_DIR/profiles/${PROFILE}.conf"
if [[ ! -f "$PROFILE_FILE" ]]; then
    echo "ERROR: Profile '$PROFILE' not found at $PROFILE_FILE"
    exit 1
fi
# shellcheck source=/dev/null
source "$PROFILE_FILE"

echo "Deploying profile: $PROFILE"
echo "Pods: $PODS"

# Ensure networks exist
bash "$ROOT_DIR/podman/networks/create-networks.sh"

# Ensure FUSE mount prefix directory exists and is owned by this user (ADR-107)
mkdir -p /tmp/aegis-fuse-mounts
chmod 755 /tmp/aegis-fuse-mounts
echo "  -> FUSE mount prefix directory ready"

# Extract aegis binary from image (atomic rename, safe while daemon is running)
echo "  -> Extracting aegis CLI from image..."
bash "$SCRIPT_DIR/install-aegis-cli.sh"

# Restart FUSE daemon to pick up new binary
echo "  -> Restarting FUSE daemon..."
systemctl --user restart aegis-fuse-daemon || true
echo "  -> FUSE daemon started"

# Deploy each pod in order
for pod in $PODS; do
    POD_DIR="$PODS_DIR/$pod"

    # Find the primary pod YAML
    POD_FILE=$(find "$POD_DIR" -name "pod-*.yaml" -type f | head -1)
    if [[ -z "$POD_FILE" ]]; then
        echo "WARNING: No pod YAML found in $POD_DIR, skipping."
        continue
    fi

    echo "  -> Deploying pod: $pod ($POD_FILE)"

    # Substitute environment variables and deploy
    envsubst < "$POD_FILE" | podman play kube --network aegis-network --replace -

    echo "  -> Pod $pod deployed."

    # Post-deploy hooks
    if [[ "$pod" == "secrets" ]]; then
        echo "  -> Bootstrapping OpenBao..."
        bash "$ROOT_DIR/scripts/bootstrap-openbao.sh"
        # Re-source .env to pick up AppRole credentials for subsequent pods
        set -a
        # shellcheck source=/dev/null
        source "$ROOT_DIR/.env"
        set +a
        echo "  -> OpenBao bootstrapped and .env reloaded"
    fi
done

echo ""
echo "Deployment complete. Run 'make status' to verify."
