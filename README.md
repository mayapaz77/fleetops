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
