# FleetOps

A Linux server management, monitoring, and infrastructure automation project.

## Project 1: Linux Server Monitoring

Goals:
- Deploy reproducible Linux virtual machines.
- Monitor server availability and health.
- Collect CPU, memory, and disk metrics.
- Detect basic alerts.
- Containerize the monitoring application.
- Deploy and manage the application using Kubernetes.

## Environment

- Windows 11
- WSL 2
- Ubuntu
- Multipass
- Ubuntu 24.04 LTS virtual machines
- Docker
- Python
- Bash
- PowerShell
- Git and GitHub

## Status

- Linux infrastructure provisioning — completed.
- SSH-based server monitoring — completed.
- Docker containerization — completed.
- Kubernetes infrastructure provisioning — completed.
- K3s cluster installation — pending.
- Kubernetes application deployment — pending.

## Infrastructure

### Architecture

FleetOps uses Multipass virtual machines for both the monitored infrastructure and the planned Kubernetes cluster.

The monitoring application infrastructure is separated from the monitored servers.

| Server | Role | CPUs | Memory | Disk |
|---|---|---:|---:|---:|
| server1 | Monitored server | 2 | 2G | 10G |
| server2 | Monitored server | 2 | 2G | 10G |
| k3s-server | Control Plane | 2 | 4G | 20G |
| k3s-worker | Worker Node | 2 | 2G | 20G |

### Infrastructure Configuration

Each virtual machine has two configuration files under the `infrastructure` directory:

- `.env` — Defines CPU, memory, and disk resources.
- `.yaml` — Defines operating system configuration through Cloud-init.

Example resource configuration:

```bash
CPU=2
MEM="4G"
DISK="20G"
```

Resource configuration is separated from provisioning logic to support reproducibility, flexibility, and reusability.

Resource files contain infrastructure settings only and must not contain passwords, tokens, or other sensitive information.

### Provisioning

The `scripts/create-servers.sh` script provisions virtual machines using their corresponding configuration files.

From the project root, run:

```bash
bash scripts/create-servers.sh server1
bash scripts/create-servers.sh server2
bash scripts/create-servers.sh k3s-server
bash scripts/create-servers.sh k3s-worker
```

The provisioning script supports:

- Dynamic configuration file selection.
- Configurable virtual machine resources.
- Configuration file validation.
- Execution from different working directories.
- Prevention of duplicate virtual machine creation.
- Reusable provisioning logic.

Only trusted resource files should be loaded because the Bash `source` command executes their contents in the current shell.

### Verification

List all virtual machines:

```bash
multipass.exe list
```

Inspect virtual machine resources:

```bash
multipass.exe info server1 server2
multipass.exe info k3s-server k3s-worker
```

All four virtual machines were successfully provisioned and their allocated resources were verified.

## WSL Network Configuration

### Background

As part of the FleetOps containerization process, we identified a dependency on Multipass in the existing monitoring script.

To support monitoring servers across different environments, including future cloud infrastructure, we decided to use SSH for remote command execution.

### Network Issues

During the initial infrastructure setup, connectivity from WSL to Multipass virtual machines failed because IPv4 forwarding was disabled on the Windows-side WSL network interface.

Enabling IP forwarding resolved the connectivity issue.

During Kubernetes infrastructure provisioning, an additional connectivity issue was discovered:

- Windows could communicate with the new virtual machines.
- WSL could communicate with the existing virtual machines.
- WSL could not communicate successfully with the new virtual machines.
- The virtual machines could communicate with each other.

Packet capture showed that ICMP echo requests reached the new virtual machines and that echo replies were generated. However, these replies were not observed on the WSL network interface.

IPv4 forwarding was disabled on the Multipass zone1 network interface.

Enabling IPv4 forwarding on that interface resolved the connectivity issue.

The exact reason why the existing virtual machines remained accessible before this change has not yet been determined.

### Network Troubleshooting

The following tools were used to investigate the connectivity issue:

- `ping` — Tests basic ICMP connectivity.
- `ip route get` — Inspects routing decisions.
- `tcpdump` — Captures and analyzes network packets.
- `Get-NetIPInterface` — Inspects Windows network interfaces and forwarding status.

Inspect the route to a virtual machine:

```bash
ip route get <server-ip>
```

Capture ICMP traffic inside a virtual machine:

```bash
multipass.exe exec k3s-server -- sudo tcpdump -ni eth0 icmp
```

Capture ICMP traffic inside WSL:

```bash
sudo tcpdump -ni eth0 icmp
```

Inspect IPv4 forwarding status from PowerShell:

```powershell
Get-NetIPInterface -AddressFamily IPv4 |
    Format-Table InterfaceIndex, InterfaceAlias, Forwarding, ConnectionState
```

### Automated Configuration

The `scripts/configure-wsl-network.ps1` script automates the required network configuration.

IPv4 forwarding is required on both:

- The Windows-side WSL network interface.
- The Multipass zone1 network interface.

The script supports:

- Dynamic network interface detection.
- Interface validation.
- IPv4 forwarding configuration.
- Reusable PowerShell functions.
- Idempotent execution.
- Error handling and meaningful exit codes.
- No hardcoded network interface indexes.

### Execution Instructions

1. Open PowerShell as Administrator.

2. Temporarily allow script execution in the current PowerShell session:

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   ```

3. Navigate to the project's `scripts` directory using its Windows-accessible path.

   To obtain this path, run the following command from the `scripts` directory in WSL:

   ```bash
   wslpath -w "$(pwd)"
   ```

4. Execute the configuration script:

   ```powershell
   .\configure-wsl-network.ps1
   ```

### Verification

Check the current virtual machine IP addresses:

```bash
multipass.exe list
```

Verify connectivity from WSL:

```bash
ping -c 2 <server-ip>
```

As of December 16, 2026, connectivity from WSL to all four virtual machines was successfully verified with zero ICMP packet loss.

| Server | Current IP address |
|---|---|
| server1 | 10.97.0.100 |
| server2 | 10.97.0.78 |
| k3s-server | 10.97.0.73 |
| k3s-worker | 10.97.0.250 |

These addresses reflect the current environment and are not guaranteed to remain unchanged.

### Known Limitations

- The script is designed for the current Windows, WSL2, and Multipass network configuration.
- IP forwarding changes network isolation behavior and should only be enabled where required.
- IP forwarding may reset after a system restart or WSL network interface recreation.
- Rerun `configure-wsl-network.ps1` when required.
- The updated script has been successfully tested with forwarding already enabled on both interfaces.
- Testing automatic activation of disabled forwarding through the updated script remains pending.

## Containerized Monitoring

### Architecture

The FleetOps monitoring application uses `monitor.py` to monitor the servers defined in `inventory.json` through SSH.

The application collects CPU, memory, and disk usage metrics, evaluates alert thresholds, and reports server availability.

The application runs inside a Docker container without depending on Multipass for monitoring.

### Build Instructions

Navigate to the `monitoring` directory and build the image:

```bash
docker build -t fleetops-monitor:1.2 .
```

The Dockerfile uses a Python slim base image, installs the OpenSSH client, and creates a dedicated non-root user named `fleetops` to follow the principle of least privilege.

### Run Instructions

From the `monitoring` directory, run:

```bash
docker run --rm \
  -v ~/.ssh/id_ed25519:/home/fleetops/.ssh/id_ed25519:ro \
  -v ~/.ssh/known_hosts:/home/fleetops/.ssh/known_hosts:ro \
  -v ./inventory.json:/home/fleetops/inventory.json:ro \
  fleetops-monitor:1.2
```

#### Runtime Options

- `--rm`: Automatically removes the container after execution completes.
- `-v`: Creates a bind mount between the host and the container.
- `:ro`: Configures the bind mount as read-only.

Three files are mounted at runtime:

- **Private SSH key:** Enables authentication against the monitored servers.
- **known_hosts:** Enables verification of known remote server identities.
- **inventory.json:** Provides external server configuration that can be updated without rebuilding the image.

The destination paths must match the home directory of the `fleetops` container user.

### Security

- The application runs as a non-root user.
- Private SSH keys are never copied into the Docker image or committed to Git.
- All runtime bind mounts are read-only.
- Server configuration is separated from application code.
- Remote server identities should be verified before adding them to `known_hosts`.

### Known Limitations

- The current private key mount relies on compatible file ownership and UID mapping between the host and the container.
- Server IP addresses may change, requiring manual updates to `inventory.json`.
- Network connectivity to the monitored servers must be configured before running the container.
- SSH authentication and trusted host keys must be configured in advance.
- The application performs a single monitoring cycle and exits. Periodic execution is not yet implemented.
- Read-only mounts prevent file modification but do not prevent the application from reading sensitive file contents.
- IP forwarding may reset after a restart or WSL network interface recreation. Rerun `configure-wsl-network.ps1` when required.

## Kubernetes

### Planned Architecture

FleetOps will use K3s, a lightweight Kubernetes distribution, deployed on dedicated Multipass virtual machines.

The planned cluster consists of:

- `k3s-server` — Control Plane node.
- `k3s-worker` — Worker node.

The existing `server1` and `server2` virtual machines will remain outside the Kubernetes cluster and continue serving as monitoring targets.

The Kubernetes cluster will provide the foundation for deploying and managing the FleetOps monitoring application.

### Learning Objectives

- Kubernetes cluster installation and configuration.
- Control Plane and Worker Node architecture.
- Container orchestration.
- Declarative configuration.
- Desired State and Actual State.
- Reconciliation loops.
- Scheduling.
- Self-healing.
- Application deployment.
- Scaling.
- Configuration and secret management.

### Current Status

- Dedicated virtual machines provisioned.
- CPU, memory, and disk allocations verified.
- Network connectivity verified.
- Network configuration automation updated.
- K3s installation pending.

### Known Limitations

- Kubernetes has not yet been installed.
- The planned cluster has a single Control Plane node and is not highly available.
- Virtual machine IP addresses may change.
- Direct SSH authentication to the new virtual machines has not yet been configured.
- Kubernetes installation and configuration automation are not yet implemented.

## Project Principles

- Infrastructure reproducibility.
- Infrastructure and application configuration separation.
- Reusable automation.
- Idempotent operations.
- Meaningful error handling.
- Principle of least privilege.
- No secrets stored in Git.
- Version-controlled infrastructure configuration.
- Incremental testing and verification.
- Documented troubleshooting and known limitations.

