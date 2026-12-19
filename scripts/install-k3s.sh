#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RESOURCE_FILE="$PROJECT_DIR/infrastructure/k3s-cluster.env"
MULTIPASS="$(command -v multipass.exe)"

# check if the resource file exists
if [[ ! -f "$RESOURCE_FILE" ]]; then
    echo "Error: Resource file not found: $RESOURCE_FILE" >&2
    exit 1
fi

# load the vars from the env file to the bash script
source "$RESOURCE_FILE"

get_ip() {
    local vm_name="$1"
    local ip

    ip="$("$MULTIPASS" info "$vm_name" | awk '/IPv4/ {print $2}' | tr -d '\r')"

    if [[ -n "$ip" ]]; then
        echo "$ip"
    else
        echo "theres no ip address for $vm_name" >&2
        return 1
    fi
}

ssh_test_connection() {
    local vm_ip="$1"
    ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER"@"$vm_ip" true || {
        echo "ssh connection failed for $vm_ip" >&2
        return 1
    }
    echo "ssh connected successfully to $vm_ip"

}

k3s_status() {
    local status=0
    local service="$1"
    local vm_ip="$2"
    ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER"@"$vm_ip" "systemctl is-active --quiet $service" || status=$?

    return "$status"
}

install_control_plane() {
    local vm_ip="$1"
    ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER"@"$vm_ip" \
        "set -o pipefail; curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='$K3S_VERSION' sh -" || {
        echo "$K3S_VERSION failed to install on $vm_ip" >&2
        return 1
    }
    echo "$K3S_VERSION installation on $vm_ip succeeded!"
}

get_k3s_token() {
    local vm_ip="$1"
    local token
    token="$(ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER"@"$vm_ip" \
        "sudo -n cat /var/lib/rancher/k3s/server/node-token")" || {
        echo "ERROR: SSH or 'sudo cat' failed while reading node-token on $vm_ip" >&2
        return 1
    }
    if [[ -n "$token" ]]; then
        echo "$token"
    else
        echo "theres no token for $vm_ip" >&2
        return 1
    fi
}


install_worker() {
    local vm_ip="$1"

    printf '%s\n' "$CONTROL_PLANE_TOKEN" | \
        ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER@$vm_ip" \
        "set -o pipefail;
         IFS= read -r K3S_TOKEN || exit 1;
         [[ -n \"\$K3S_TOKEN\" ]] || exit 1;

         curl -sfL https://get.k3s.io | \
             INSTALL_K3S_VERSION='$K3S_VERSION' \
             K3S_URL='https://$SERVER_IP:6443' \
             K3S_TOKEN=\"\$K3S_TOKEN\" sh -" || {
        echo "ERROR: Failed installing $K3S_VERSION on $vm_ip" >&2
        return 1
    }

    echo "$K3S_VERSION installation on $vm_ip succeeded!"
}

status_actions() {
    local service="$1"
    local vm_ip="$2"
    local status=0
    k3s_status "$service" "$vm_ip" || status=$?

    case $status in
        0)
            echo "$service is running on $vm_ip"
            ;;
        3)
            echo "$service is down (inactive or failed) on $vm_ip" >&2
            echo "trying to start the service (future command)"
            ;;
        4)
            echo "$service service does not exist on $vm_ip" >&2
            if [[ "$service" == "k3s" ]]; then
                #install_control_plane "$vm_ip"
                :
            elif [[ "$service" == "k3s-agent" ]]; then
                #install_worker "$vm_ip"
                :
            else
                echo "Unsupported service: $service" >&2
                return 1
            fi
            ;;
        255)
            echo "SSH connection failed (timeout, auth, or network error) On $vm_ip" >&2
            return 1
            ;;
        *)
            echo "Unexpected error (exit code: $status) on $vm_ip" >&2
            return 1
            ;;
    esac

}

SERVER_IP="$(get_ip "$K3S_SERVER")"
WORKER_IP="$(get_ip "$K3S_WORKER")"
echo "Server IP:$SERVER_IP"
echo "Worker IP:$WORKER_IP"


ssh_test_connection "$SERVER_IP"
ssh_test_connection "$WORKER_IP"

status_actions "k3s" "$SERVER_IP"

CONTROL_PLANE_TOKEN="$(get_k3s_token "$SERVER_IP")"

status_actions "k3s-agent" "$WORKER_IP"

unset CONTROL_PLANE_TOKEN
