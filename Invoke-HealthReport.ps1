<#
.SYNOPSIS
Collects VM inventory, host utilization and datastore capacity from vCenter and
writes CSV files plus one HTML health report.

.DESCRIPTION
Read-only. Connects to vCenter, runs the reporting functions in
src/VMwareMonitoring.psm1, writes the files to -OutputPath and disconnects.

.PARAMETER VCenter
vCenter Server name or IP address.

.PARAMETER Credential
Optional. If omitted, Connect-VIServer uses the current session or prompts.

.PARAMETER OutputPath
Folder for the reports. Defaults to .\reports next to this script.

.PARAMETER HostWarnPercentUsed
Hosts at or above this CPU or memory percentage are flagged Warning. Default 80.

.PARAMETER DatastoreWarnPercentFree
Datastores below this free-space percentage are flagged Warning. Default 20.

.EXAMPLE
.\Invoke-HealthReport.ps1 -VCenter vcenter.lab.local -Credential (Get-Credential)
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$VCenter,

    [pscredential]$Credential,

    [string]$OutputPath = (Join-Path $PSScriptRoot 'reports'),

    [ValidateRange(1, 99)]
    [int]$HostWarnPercentUsed = 80,

    [ValidateRange(1, 99)]
    [int]$DatastoreWarnPercentFree = 20
)

$ErrorActionPreference = 'Stop'

Import-Module VMware.VimAutomation.Core
Import-Module (Join-Path (Join-Path $PSScriptRoot 'src') 'VMwareMonitoring.psm1') -Force

$connectParams = @{ Server = $VCenter }
if ($Credential) { $connectParams.Credential = $Credential }

$null = Connect-VIServer @connectParams

try {
    $inventory  = @(Get-VmInventory)
    $hosts      = @(Get-HostUtilization -WarnPercentUsed $HostWarnPercentUsed)
    $datastores = @(Get-DatastoreCapacity -WarnPercentFree $DatastoreWarnPercentFree)
    $summary    = Get-HealthSummary -Inventory $inventory -Hosts $hosts -Datastores $datastores

    $files = Export-HealthReport -VCenter $VCenter -Inventory $inventory -Hosts $hosts `
        -Datastores $datastores -Summary $summary -OutputPath $OutputPath

    Write-Information "Report written: $($files.Html)" -InformationAction Continue
    $summary
}
finally {
    Disconnect-VIServer -Server $VCenter -Confirm:$false -ErrorAction SilentlyContinue
}
