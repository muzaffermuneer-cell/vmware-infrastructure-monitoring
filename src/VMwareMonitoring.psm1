# VMwareMonitoring.psm1
# Read-only reporting helpers for VMware vSphere. Every function only reads from
# vCenter (Get-* cmdlets); nothing here changes the environment.
# Requires an open Connect-VIServer session (see Invoke-HealthReport.ps1).

function Get-VmInventory {
    <#
    .SYNOPSIS
    Returns one row per VM with sizing, placement, storage and guest details.
    #>
    [CmdletBinding()]
    param()

    # Build a lookup once so we do not query datastores per VM.
    $datastoreNames = @{}
    foreach ($ds in Get-Datastore) {
        $datastoreNames[[string]$ds.Id] = $ds.Name
    }

    foreach ($vm in Get-VM) {
        $datastores = foreach ($id in $vm.DatastoreIdList) { $datastoreNames[[string]$id] }

        [pscustomobject]@{
            Name          = $vm.Name
            PowerState    = [string]$vm.PowerState
            VMHost        = $vm.VMHost.Name
            NumCpu        = $vm.NumCpu
            MemoryGB      = [math]::Round($vm.MemoryGB, 1)
            ProvisionedGB = [math]::Round($vm.ProvisionedSpaceGB, 1)
            UsedGB        = [math]::Round($vm.UsedSpaceGB, 1)
            Datastores    = ($datastores -join ';')
            GuestOS       = $vm.Guest.OSFullName
            ToolsStatus   = [string]$vm.ExtensionData.Guest.ToolsStatus
            IPAddress     = ($vm.Guest.IPAddress -join ';')
        }
    }
}

function Get-HostUtilization {
    <#
    .SYNOPSIS
    Returns CPU and memory utilization per ESXi host, flagged against a threshold.
    #>
    [CmdletBinding()]
    param(
        [ValidateRange(1, 99)]
        [int]$WarnPercentUsed = 80
    )

    foreach ($h in Get-VMHost) {
        $cpuPct = 0
        if ($h.CpuTotalMhz -gt 0) {
            $cpuPct = [math]::Round(100 * $h.CpuUsageMhz / $h.CpuTotalMhz, 1)
        }
        $memPct = 0
        if ($h.MemoryTotalGB -gt 0) {
            $memPct = [math]::Round(100 * $h.MemoryUsageGB / $h.MemoryTotalGB, 1)
        }

        if ([string]$h.ConnectionState -ne 'Connected') {
            $status = 'Check connection'
        }
        elseif ($cpuPct -ge $WarnPercentUsed -or $memPct -ge $WarnPercentUsed) {
            $status = 'Warning'
        }
        else {
            $status = 'OK'
        }

        [pscustomobject]@{
            Host            = $h.Name
            ConnectionState = [string]$h.ConnectionState
            CpuUsedPercent  = $cpuPct
            MemUsedPercent  = $memPct
            MemTotalGB      = [math]::Round($h.MemoryTotalGB, 1)
            Status          = $status
        }
    }
}

function Get-DatastoreCapacity {
    <#
    .SYNOPSIS
    Returns capacity and free space per datastore, flagged when free space is low.
    #>
    [CmdletBinding()]
    param(
        [ValidateRange(1, 99)]
        [int]$WarnPercentFree = 20
    )

    foreach ($ds in Get-Datastore) {
        $pctFree = 0
        if ($ds.CapacityGB -gt 0) {
            $pctFree = [math]::Round(100 * $ds.FreeSpaceGB / $ds.CapacityGB, 1)
        }

        [pscustomobject]@{
            Datastore   = $ds.Name
            Type        = $ds.Type
            CapacityGB  = [math]::Round($ds.CapacityGB, 1)
            FreeGB      = [math]::Round($ds.FreeSpaceGB, 1)
            PercentFree = $pctFree
            Status      = if ($pctFree -lt $WarnPercentFree) { 'Warning' } else { 'OK' }
        }
    }
}

function Get-HealthSummary {
    <#
    .SYNOPSIS
    Rolls the three data sets up into a short summary object.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Inventory,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Hosts,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Datastores
    )

    $poweredOn = @($Inventory | Where-Object { $_.PowerState -eq 'PoweredOn' })

    [pscustomobject]@{
        VMsTotal                = $Inventory.Count
        VMsPoweredOn            = $poweredOn.Count
        PoweredOnToolsNotOk     = @($poweredOn | Where-Object { $_.ToolsStatus -ne 'toolsOk' }).Count
        HostsTotal              = $Hosts.Count
        HostsWithWarning        = @($Hosts | Where-Object { $_.Status -ne 'OK' }).Count
        DatastoresTotal         = $Datastores.Count
        DatastoresLowFreeSpace  = @($Datastores | Where-Object { $_.Status -ne 'OK' }).Count
    }
}

function Export-HealthReport {
    <#
    .SYNOPSIS
    Writes the data sets to CSV files and a single HTML report. Returns the file paths.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$VCenter,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Inventory,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Hosts,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Datastores,
        [Parameter(Mandatory)][object]$Summary,
        [Parameter(Mandatory)][string]$OutputPath
    )

    $null = New-Item -ItemType Directory -Path $OutputPath -Force
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'

    $paths = [pscustomobject]@{
        Inventory  = Join-Path $OutputPath "vm-inventory-$stamp.csv"
        Hosts      = Join-Path $OutputPath "host-utilization-$stamp.csv"
        Datastores = Join-Path $OutputPath "datastore-capacity-$stamp.csv"
        Html       = Join-Path $OutputPath "health-report-$stamp.html"
    }

    $Inventory  | Export-Csv -Path $paths.Inventory  -NoTypeInformation
    $Hosts      | Export-Csv -Path $paths.Hosts      -NoTypeInformation
    $Datastores | Export-Csv -Path $paths.Datastores -NoTypeInformation

    $style = '<style>' +
        'body{font-family:Segoe UI,Arial,sans-serif;margin:24px}' +
        'table{border-collapse:collapse;margin-bottom:24px}' +
        'th,td{border:1px solid #ccc;padding:4px 8px;font-size:13px;text-align:left}' +
        'th{background:#f0f0f0}' +
        '</style>'

    $body = @(
        "<h1>vSphere health report: $VCenter</h1>"
        "<p>Generated $(Get-Date -Format 'yyyy-MM-dd HH:mm')</p>"
        '<h2>Summary</h2>'
        ($Summary    | ConvertTo-Html -As List -Fragment | Out-String)
        '<h2>Hosts</h2>'
        ($Hosts      | ConvertTo-Html -Fragment | Out-String)
        '<h2>Datastores</h2>'
        ($Datastores | ConvertTo-Html -Fragment | Out-String)
        '<h2>Virtual machines</h2>'
        ($Inventory  | ConvertTo-Html -Fragment | Out-String)
    ) -join "`n"

    ConvertTo-Html -Title 'vSphere health report' -Head $style -Body $body |
        Set-Content -Path $paths.Html -Encoding UTF8

    $paths
}

Export-ModuleMember -Function Get-VmInventory, Get-HostUtilization, Get-DatastoreCapacity, Get-HealthSummary, Export-HealthReport
