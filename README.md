# Import-DSvRepo

Wrapper script that imports a [DSvClient](https://github.com/MichaelRyom/DSvClient)-downloaded
VMware repository into vCenter in one go. Calls into the
[DSvRepoImport](https://github.com/MichaelRyom/Import-DSvRepo) PowerShell module.

## What it does

In order, the script:

1. **Connects** to vCenter (both `Connect-VIServer` and `Connect-CisServer`) using one set of API credentials and stores VCSA OS root credentials separately for SSH/SFTP access.
2. **`Import-VsanHclDatabase`** — uploads `all.json` (vSAN Hardware Compatibility List) via PowerCLI.
3. **`Import-VsanReleaseCatalog`** — uploads `results.json` (vSAN release catalog) via the vSAN managed object API.
4. **`Import-VcgDatabase`** — uploads `vvs_data.gz` (VCG hardware compatibility database) by extracting it locally, SFTPing it to the VCSA and running `hcl_datastore.py` over SSH.
5. **(Optional) `Get-VlcmOfflineBundle | Remove-VlcmOfflineBundle`** — when run with `-CleanupBeforeImport`, removes any previously imported depots whose description matches `DSv:*`, `*metadata*.zip` or `*-scripts.zip`. Off by default to avoid accidentally deleting working depots.
6. **`Import-VlcmOfflineBundle`** — repackages every matched depot in the DSv repo into vLCM-importable self-contained bundles and imports each via the offline-depot REST API. Supports all four DSv depot types (`main/`, `addon-main/`, `iovp-main/`, `vmtools-main/`).
7. **Disconnects** from vCenter on exit (success or failure).

VCSA appliance updates (`valm/`) are **not** included in this flow because patching the appliance is destructive. Use `New-VcsaPatchIso` from the module manually when you want to do that.

## Requirements

- **Windows PowerShell 5.1**
- The [DSvRepoImport](https://github.com/MichaelRyom/Import-DSvRepo) module installed in `$env:PSModulePath`.
  - Pulls in PowerCLI (`VMware.VimAutomation.Core`, `VMware.VimAutomation.Cis.Core`, `VMware.VimAutomation.Storage`), `WinSCP` and `Posh-SSH` as dependencies.
- A DSv repo on disk that includes some or all of:
  - `all.json` / `results.json` / `vvs_data.gz`
  - `main/`, `addon-main/`, `iovp-main/`, `vmtools-main/` depot folders
- Network access to the vCenter API and SSH access to the VCSA root account.

## Installation

```powershell
# Install the module first (see ../DSvRepoImport/README.md)

# Drop the script anywhere
Copy-Item .\Import-DSvRepo.ps1 "$env:USERPROFILE\Scripts\"
```

## Usage

```powershell
# Import everything
.\Import-DSvRepo.ps1 -VCenterServer vcsa.domain.local -RepoPath "D:\VMware-repo"

# Only ESXi 8.0.3 (any patch level)
.\Import-DSvRepo.ps1 -VCenterServer vcsa.domain.local -RepoPath "D:\VMware-repo" `
    -VersionFilter '*8.0.3*'

# Only one specific ESXi build
.\Import-DSvRepo.ps1 -VCenterServer vcsa.domain.local -RepoPath "D:\VMware-repo" `
    -VersionFilter '*8.0.3*' -BuildFilter '25205845'

# Combine multiple depot types
.\Import-DSvRepo.ps1 -VCenterServer vcsa.domain.local -RepoPath "D:\VMware-repo" `
    -VersionFilter @('*8.0.3*','*8.0-Addon*','*8.0-IOVP*','*8.0-vmtools*')

# Wipe previously imported DSv depots before importing
.\Import-DSvRepo.ps1 -VCenterServer vcsa.domain.local -RepoPath "D:\VMware-repo" `
    -VersionFilter '*8.0.3*' -CleanupBeforeImport
```

You will be prompted for two sets of credentials at startup:

1. **vCenter API credentials** — used by PowerCLI for sections 2, 3, 6 (e.g. `administrator@vsphere.local`).
2. **VCSA OS root credentials** — used for SSH/SFTP into the appliance for sections 4 and 6.

## Parameters

| Name                  | Required | Description                                                                                  |
| --------------------- | -------- | -------------------------------------------------------------------------------------------- |
| `VCenterServer`       | yes      | FQDN or IP of the vCenter Server.                                                            |
| `RepoPath`            | yes      | Path to the DSv-downloaded `VMware-repo` root directory.                                     |
| `VCSAUser`            | no       | Username for the VCSA OS prompt. Defaults to `root`.                                         |
| `VersionFilter`       | no       | Wildcard pattern(s) matched against metadata.zip filenames. Default `'*'` (all).             |
| `BuildFilter`         | no       | Wildcard pattern(s) matched against build numbers within a matched metadata.zip.             |
| `CleanupBeforeImport` | no       | Switch. When set, removes all previously imported DSv depots before importing. **Off by default.** |

## Notes

- **Re-running is safe by default.** vLCM internally deduplicates VIBs by content hash, so the same VIB imported twice doesn't waste disk space on the appliance. The script also tracks already-uploaded VIBs across the run to avoid re-uploading them.
- **Patches are destructive — `valm/` is intentionally NOT imported.** Build the ISO with `New-VcsaPatchIso` from the module and apply it manually via `software-packages stage --iso` / `software-packages install --iso` from the VCSA shell.
- **Why two credential prompts?** The vCenter API user (e.g. an SSO admin) generally cannot SSH into the appliance, and the VCSA root user generally cannot run vSphere API calls. The script needs both.
- **No telemetry. No external network calls** beyond the vCenter REST API and SSH to the VCSA you specified.

## Module reference

For details on the underlying functions, parameters, the bundle repackaging
strategy and per-depot-type behavior, see [DSvRepoImport README](../DSvRepoImport/README.md).
