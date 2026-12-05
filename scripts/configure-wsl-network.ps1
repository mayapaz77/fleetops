try {
    # get the interfaces named WSL
    $wslInterfaces = @(Get-NetIPConfiguration -InterfaceAlias "*WSL*" -ErrorAction Stop)
} catch {
    Write-Host "ERROR: $_"
    exit 1
}
# checking the number of interfaces
if ($wslInterfaces.Count -eq 0) {
    Write-Host "ERROR: No WSL interfaces"
    exit 1
}
elseif ($wslInterfaces.Count -eq 1) {

    # getting the exact name of the interface
    $wslInterfaceAlias = $wslInterfaces[0].InterfaceAlias
    
    try {
        $ForwardingStatus = (Get-NetIPInterface -AddressFamily IPv4 -InterfaceAlias $wslInterfaceAlias -ErrorAction Stop | Select-Object InterfaceAlias, Forwarding).Forwarding
    } catch {
        Write-Host "ERROR: $_"
        exit 1
    }
    
    if ($ForwardingStatus -eq "Enabled") {
        Write-Host "NOTICE: WSL interface IP Forwarding is already enabled"
        exit 0
    }
    else {
        # Get the single InterfaceIndex
        $index = $wslInterfaces[0].InterfaceIndex

        try {
            # enabling the interface ip forwarding
            Set-NetIPInterface -InterfaceIndex $index -AddressFamily IPv4 -Forwarding Enabled -ErrorAction Stop
            Write-Host "Interface $wslInterfaceAlias IP Forwarding enabled"
            exit 0
        } catch {
            Write-Host "ERROR: $_"
            exit 1
        }
    }
}
else {
    Write-Host "ERROR: There are more than 1 interface. cant perform action."
    exit 1
}
