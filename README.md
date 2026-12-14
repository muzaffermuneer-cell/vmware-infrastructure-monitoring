# vmware-infrastructure-monitoring

PowerCLI scripts that collect VM inventory, ESXi host utilization and datastore
capacity from vCenter and write CSV files plus one HTML health report.

All functions are **read-only**: they use `Get-*` cmdlets only and change nothing in vCenter.

## What it reports

| Report | Columns |
|---|---|
| VM inventory | Name, PowerState, VMHost, NumCpu, MemoryGB, ProvisionedGB, UsedGB, Datastores, GuestOS, ToolsStatus, IPAddress |
| Host utilization | Host, ConnectionState, CpuUsedPercent, MemUsedPercent, MemTotalGB, Status |
| Datastore capacity | Datastore, Type, CapacityGB, FreeGB, PercentFree, Status |
| Summary | VM counts, hosts with warnings, datastores with low free space, powered-on VMs where VMware Tools is not OK |

Hosts are flagged `Warning` at 80% CPU or memory by default. Datastores are flagged `Warning` below 20% free. Both thresholds are parameters.

## Requirements

- PowerShell 5.1 or 7+
- VMware PowerCLI: `Install-Module VMware.PowerCLI -Scope CurrentUser`
- A vCenter account with read-only permission

## Usage

```powershell
.\Invoke-HealthReport.ps1 -VCenter vcenter.lab.local -Credential (Get-Credential)

# Custom thresholds and output folder
.\Invoke-HealthReport.ps1 -VCenter vcenter.lab.local -Credential (Get-Credential) `
    -HostWarnPercentUsed 85 -DatastoreWarnPercentFree 15 -OutputPath C:\Reports
```

Files are written to `reports/` with a timestamp:

- `vm-inventory-<timestamp>.csv`
- `host-utilization-<timestamp>.csv`
- `datastore-capacity-<timestamp>.csv`
- `health-report-<timestamp>.html`

## Layout

```
Invoke-HealthReport.ps1      entry point: connect, collect, export, disconnect
src/VMwareMonitoring.psm1    reusable functions (inventory, hosts, datastores, summary, export)
```

## Design notes

- Datastore names are looked up once and reused, so inventory does not query datastores per VM.
- Credentials are never stored; pass `-Credential` or use an existing session. Credential files are in `.gitignore`.
- `reports/` is in `.gitignore` because reports contain internal VM and host names.

## Status

Tested with: _add your vCenter version, PowerCLI version and environment size here after you run it._

## Ideas for next steps

- Pester tests with mocked PowerCLI cmdlets
- A scheduled run that emails the HTML report
- Export history to compare capacity trends over time
