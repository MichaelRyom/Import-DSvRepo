# VMware vCenter Offline Data Import Script
# Imports vSAN HCL, vSAN Release Catalog, VCG compatibility data, and offline depot bundles
# from a DSvClient-downloaded VMware repo into vCenter.

#Requires -Modules VMwareRepoImport

param(
    [Parameter(Mandatory)]
    [string]$VCenterServer,

    [Parameter(Mandatory)]
    [string]$RepoPath,

    [string]$VCSAUser = "root",

    # Wildcard pattern(s) to filter metadata.zip filenames.
    # Examples: '*8.0*', '*8.0.3*', @('*8.0.3*','*9.0*')
    [string[]]$VersionFilter = @('*'),

    # Optional: filter individual builds within a matched metadata.zip.
    # Build numbers are the trailing digits, e.g. 25205845, 24022510.
    # Examples: '25205845' (single build), '252*' (any 252-prefixed build)
    [string[]]$BuildFilter = @(),

    # Remove ALL previously imported DSv depots (matching descriptions like 'DSv:*')
    # before importing. Off by default to avoid accidentally deleting working depots
    # from previous runs that the current run won't replace.
    [switch]$CleanupBeforeImport
)

# --- Credentials ---
# Two different identities are needed:
#   1. vCenter API user  - used for vSphere/vSAN cmdlets and the REST API (sections 1, 2, 4)
#   2. VCSA OS root user - used for SSH/SFTP into the appliance shell (sections 3 and 4)
$vCenterCred = Get-Credential -Message "vCenter API credentials (e.g. administrator@vsphere.local)"
$vcsaCred    = Get-Credential -UserName $VCSAUser -Message "VCSA OS root credentials (for SSH/SFTP into the appliance)"

# --- Connect to vCenter ---
Write-Host "`nConnecting to vCenter: $VCenterServer" -ForegroundColor Cyan
Connect-VIServer  -Server $VCenterServer -Credential $vCenterCred | Out-Null
Connect-CisServer -Server $VCenterServer -Credential $vCenterCred | Out-Null

try {
    # --- 1. vSAN HCL Database ---
    $hclFile = Join-Path $RepoPath "all.json"
    if (Test-Path $hclFile) {
        Import-VsanHclDatabase -FilePath $hclFile
    }

    # --- 2. vSAN Release Catalog ---
    $releaseFile = Join-Path $RepoPath "results.json"
    if (Test-Path $releaseFile) {
        Import-VsanReleaseCatalog -FilePath $releaseFile
    }

    # --- 3. VCG Compatibility Database (SSH/SFTP - no vCenter API needed) ---
    $vvsFile = Join-Path $RepoPath "vvs_data.gz"
    if (Test-Path $vvsFile) {
        Import-VcgDatabase -FilePath $vvsFile -VCSAHost $VCenterServer -Credential $vcsaCred
    }

    # --- 4a. Optional cleanup: Remove ALL previously imported DSv depots ---
    # This is OPT-IN (-CleanupBeforeImport) to avoid accidentally deleting working
    # depots from earlier runs that the current run will not replace. Use it when
    # you want a clean slate.
    if ($CleanupBeforeImport) {
        Write-Host "`nRemoving previously imported DSv depots..." -ForegroundColor Cyan
        $existing = Get-VlcmOfflineBundle -VCenterServer $VCenterServer
        $staleDepots = $existing | Where-Object {
            $_.Description -like '*metadata*.zip' -or
            $_.Description -like '*-scripts.zip' -or
            $_.Description -like 'DSv:*'
        }
        if ($staleDepots) {
            Write-Host "Removing $($staleDepots.Count) DSv depot(s)..." -ForegroundColor Cyan
            $staleDepots | Remove-VlcmOfflineBundle
        } else {
            Write-Host "  No DSv depots found." -ForegroundColor Green
        }
    }

    # --- 4b. Repackage and import complete depots (metadata + VIBs) ---
    Import-VlcmOfflineBundle -Path $RepoPath `
        -VCenterServer $VCenterServer `
        -Credential $vcsaCred `
        -VersionFilter $VersionFilter `
        -BuildFilter $BuildFilter
} finally {
    # --- Disconnect ---
    Disconnect-CisServer -Server $VCenterServer -Confirm:$false -ErrorAction SilentlyContinue
    Disconnect-VIServer  -Server $VCenterServer -Confirm:$false -ErrorAction SilentlyContinue
}

Write-Host "`nDone!" -ForegroundColor Green
