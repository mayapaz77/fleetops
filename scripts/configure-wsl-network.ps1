function Enable-IPForwarding {
    param (
        [array]$interfaceObject,
        [string]$interfaceName
    )

    # Validate the number of interfaces
    if ($interfaceObject.Count -ne 1) {
        throw "Expected exactly one $interfaceName interface. Found $($interfaceObject.Count)."
    }

    # Get interface details
    $interfaceAlias = $interfaceObject[0].InterfaceAlias
    $index = $interfaceObject[0].InterfaceIndex

    # Get forwarding status
    $ForwardingStatus = (
        Get-NetIPInterface `
            -InterfaceIndex $index `
            -AddressFamily IPv4 `
            -ErrorAction Stop
    ).Forwarding

    if ($ForwardingStatus -eq "Enabled") {
        Write-Host "NOTICE: $interfaceAlias IP Forwarding is already enabled"
    }
    else {
        # Enable IP forwarding
        Set-NetIPInterface `
            -InterfaceIndex $index `
            -AddressFamily IPv4 `
            -Forwarding Enabled `
            -ErrorAction Stop

        Write-Host "Interface $interfaceAlias IP Forwarding enabled"
    }
}

try {
    # Get the interfaces
    $wslInterfaces = @(
        Get-NetIPConfiguration `
            -InterfaceAlias "*WSL*" `
            -ErrorAction Stop
    )

    $multipassZone1 = @(
        Get-NetIPConfiguration `
            -InterfaceAlias "*Multipass*zone1*" `
            -ErrorAction Stop
    )

    # Enable forwarding on both interfaces
    Enable-IPForwarding `
        -interfaceObject $wslInterfaces `
        -interfaceName "WSL"

    Enable-IPForwarding `
        -interfaceObject $multipassZone1 `
        -interfaceName "Multipass Zone1"
}
catch {
    Write-Host "ERROR: $_"
    exit 1
}

exit 0
