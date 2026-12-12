# FleetOps

A Linux server management and monitoring project.

## Project 1: Linux Server Monitoring

Goals:
- Deploy reproducible Linux virtual machines
- Monitor server availability and health
- Collect CPU, memory, and disk metrics
- Detect basic alerts

## Environment

- Windows 11
- WSL 2
- Ubuntu 26.04.1 LTS

## Status

Initial setup in progress.


## WSL Network Configuration

### Background

As part of the FleetOps containerization process, we identified a dependency on Multipass in the existing monitoring script.

To support monitoring servers across different environments, including future cloud infrastructure, we decided to use SSH for remote command execution.

### Network Issue

SSH connections from WSL to the Multipass virtual machines failed because IPv4 forwarding was disabled on the Windows-side WSL network interface.

Enabling IP forwarding resolved the connectivity issue.

### Automated Configuration

The `scripts/configure-wsl-network.ps1` script automates the required network configuration.

The script supports:

- Dynamic WSL network interface detection.
- Idempotent execution.
- Error handling and meaningful exit codes.

### Execution Instructions

1. Open PowerShell as Administrator.

2. Temporarily allow script execution in the current PowerShell session:

   ```powershell
   Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
   ```

3. Navigate to the project's `scripts` directory using its Windows-accessible path. To obtain this path, run the following command from the `scripts` directory in WSL:

   ```bash
   wslpath -w "$(pwd)"
   ```

4. Execute the configuration script:

   ```powershell
   .\configure-wsl-network.ps1
   ```

### Known Limitations

- The script is designed for the current Windows, WSL2 and Multipass network configuration.
- IP forwarding changes network isolation behavior and should only be enabled where required.
- Configuration persistence after a system restart has not yet been verified.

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
- IP forwarding may reset after a restart or WSL network
  interface recreation. Rerun configure-wsl-network.ps1
  when required.
