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

verify_cluster_nodes() {
    local vm_ip="$1"

    ssh -o BatchMode=yes -o ConnectTimeout=5 \
        "$SSH_USER@$vm_ip" \
        "sudo -n kubectl wait \
            --for=condition=Ready \
            node/$K3S_SERVER \
            node/$K3S_WORKER \
            --timeout=120s" || {
        echo "ERROR: Cluster nodes are not ready" >&2
        return 1
    }

    echo "Both cluster nodes are ready"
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

api_check() {
    local i
    local vm_ip="$1"
    local api_status
    for i in {1..12}; do
        if api_status="$(ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER"@"$vm_ip" \
            "sudo -n kubectl get --request-timeout=5s --raw=/readyz")" \
            && [[ "$api_status" == "ok" ]]; then

            echo "API Server is ready for requests"
            return 0
        fi

        echo "Waiting for API Server (attempt $i/12)..." >&2

        if [[ "$i" -ne 12 ]]; then
            sleep 5
        fi
    done
    echo "API Server failed and is not ready for requests" >&2
    return 1
}

check_k3s_version() {
    local vm_ip="$1"
    local installed_version

    installed_version="$(ssh -o BatchMode=yes -o ConnectTimeout=5 \
        "$SSH_USER@$vm_ip" \
        "k3s --version" | awk 'NR==1 {print $3}')" || {
        echo "ERROR: Could not check K3s version on $vm_ip" >&2
        return 1
    }

    if [[ "$installed_version" != "$K3S_VERSION" ]]; then
        echo "ERROR: K3s version mismatch on $vm_ip" >&2
        echo "Expected: $K3S_VERSION" >&2
        echo "Installed: $installed_version" >&2
        return 1
    fi

    echo "K3s version verified on $vm_ip: $installed_version"
}

configure_kubeconfig() {
    local vm_ip="$1"
    local config_path="$HOME/.kube/config"
    local temp_config

    if [[ -e "$config_path" || -L "$config_path" ]]; then
        echo "Existing kubeconfig found. Skipping configuration."
        return 0
    fi

    mkdir -p -m 700 "$HOME/.kube" || return 1

    temp_config="$(mktemp "$HOME/.kube/config.XXXXXX")" || return 1

    if ! ssh -o BatchMode=yes -o ConnectTimeout=5 \
        "$SSH_USER@$vm_ip" \
        "sudo -n cat /etc/rancher/k3s/k3s.yaml" |
        sed "s|https://127.0.0.1:6443|https://$vm_ip:6443|g" \
        > "$temp_config"; then

        rm -f "$temp_config"
        echo "ERROR: Failed to retrieve kubeconfig" >&2
        return 1
    fi

    if ! kubectl --kubeconfig="$temp_config" \
        --request-timeout=10s get nodes >/dev/null; then

        rm -f "$temp_config"
        echo "ERROR: Kubeconfig validation failed" >&2
        return 1
    fi

    chmod 600 "$temp_config" || return 1
    mv -n "$temp_config" "$config_path" || return 1

    echo "Kubeconfig configuration completed"
}


check_installation_residue() {
    local vm_ip="$1"
    local path
    local result

    local paths=(
        "/usr/local/bin/k3s"
        "/etc/rancher/k3s"
        "/var/lib/rancher/k3s"
    )

    for path in "${paths[@]}"; do
        result="$(ssh -o BatchMode=yes -o ConnectTimeout=5 \
            "$SSH_USER@$vm_ip" \
            "sudo -n sh -c 'if [ -e \"$path\" ] || [ -L \"$path\" ]; then echo exists; else echo missing; fi'")" || {
            echo "ERROR: Could not check $path on $vm_ip" >&2
            return 1
        }

        if [[ "$result" != "missing" ]]; then
            echo "ERROR: Installation blocked on $vm_ip: $path ($result)" >&2
            return 1
        fi
    done

    echo "No known K3s installation residue found on $vm_ip"
    return 0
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

service_is_missing() {
    local vm_ip="$1"
    local service_name="$2"
    local status
    status="$(ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER"@"$vm_ip" \
        "systemctl show $service_name -p LoadState --value")" || {
        echo "ERROR: SSH or 'systemctl show' failed on $vm_ip" >&2
        return 1
    }
    if [[ "$status" == "not-found" ]]; then
        return 0
    else
        echo "service $service_name installation blocked on $vm_ip with load state: $status" >&2
        return 1
    fi
}


start_service() {
    local vm_ip="$1"
    local service_name="$2"
    ssh -o BatchMode=yes -o ConnectTimeout=5 "$SSH_USER"@"$vm_ip" "sudo -n systemctl start $service_name" || {
        echo "failed to ssh or start the service $service_name on $vm_ip" >&2
        return 1
    }

    if k3s_status "$service_name" "$vm_ip"; then
        echo "service $service_name is up"
    else
        echo "service $service_name is down and could not be started" >&2
        return 1
    fi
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
            start_service "$vm_ip" "$service"
            ;;
        4)
            echo "$service is missing on $vm_ip. Checking installation safety."

            service_is_missing "$vm_ip" "$service" || return 1
            check_installation_residue "$vm_ip" || return 1

            case "$service" in
                k3s)
                    install_control_plane "$vm_ip" || return 1
                    ;;
                k3s-agent)
                    install_worker "$vm_ip" || return 1
                    ;;
                *)
                    echo "ERROR: Unsupported service: $service" >&2
                    return 1
                    ;;
            esac

            if ! k3s_status "$service" "$vm_ip"; then
                echo "ERROR: $service is not active after installation" >&2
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
check_k3s_version "$SERVER_IP"

api_check "$SERVER_IP"

CONTROL_PLANE_TOKEN="$(get_k3s_token "$SERVER_IP")"

status_actions "k3s-agent" "$WORKER_IP"
check_k3s_version "$WORKER_IP"

unset CONTROL_PLANE_TOKEN

verify_cluster_nodes "$SERVER_IP"
configure_kubeconfig "$SERVER_IP"
