param(
    [string]$OutputPath = "$env:USERPROFILE\Desktop\pxease-windows-worker-evidence.txt",
    [string]$TargetWimPath = "",
    [string]$BootWimPath = "",
    [string]$InstallWimPath = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Continue"

$parent = Split-Path -Parent $OutputPath
if ($parent -and -not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}

function Add-Section {
    param([string]$Title)
    Add-Content -LiteralPath $OutputPath -Value "`r`n=== $Title ==="
}

function Add-Text {
    param([AllowNull()][object]$Value)
    if ($null -eq $Value) {
        Add-Content -LiteralPath $OutputPath -Value "(no result)"
    } else {
        ($Value | Out-String -Width 240).TrimEnd() | Add-Content -LiteralPath $OutputPath
    }
}

function Add-Command {
    param(
        [string]$Title,
        [scriptblock]$Action
    )
    Add-Section $Title
    try {
        Add-Text (& $Action 2>&1)
    } catch {
        Add-Text ("ERROR: " + $_.Exception.Message)
    }
}

Set-Content -LiteralPath $OutputPath -Value "PXEase Windows worker evidence (read-only)"
Add-Text ("captured-utc: " + [DateTime]::UtcNow.ToString("o"))
Add-Text ("computer: " + $env:COMPUTERNAME)
Add-Text "This report contains no password or credential material."

Add-Command "Operating system and architecture" {
    Get-CimInstance Win32_OperatingSystem |
        Select-Object Caption, Version, BuildNumber, OSArchitecture, CSName, LastBootUpTime
    Get-CimInstance Win32_ComputerSystem |
        Select-Object Manufacturer, Model, SystemType, TotalPhysicalMemory
    Get-CimInstance Win32_Processor |
        Select-Object Name, Manufacturer, AddressWidth, Architecture, NumberOfLogicalProcessors
}

Add-Command "DISM and Windows tool paths" {
    $names = @("dism.exe", "copype.cmd", "MakeWinPEMedia.cmd", "oscdimg.exe", "imagex.exe")
    foreach ($name in $names) {
        $commands = @(Get-Command $name -ErrorAction SilentlyContinue)
        if ($commands.Count -eq 0) {
            [PSCustomObject]@{ Name = $name; Status = "not found" }
        } else {
            $commands | Select-Object Name, CommandType, Source, Version
        }
    }
}

Add-Command "Windows Kits registrations" {
    $paths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots"
    )
    foreach ($path in $paths) {
        if (Test-Path -LiteralPath $path) {
            Get-ItemProperty -LiteralPath $path | Select-Object PSPath, *
        }
    }
}

Add-Command "ADK and WinPE installed products" {
    $roots = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall"
    )
    foreach ($root in $roots) {
        if (Test-Path -LiteralPath $root) {
            Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue |
                ForEach-Object {
                    $item = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
                    if ($item.DisplayName -match "Assessment and Deployment|Windows Preinstallation|WinPE|Windows PE") {
                        $item | Select-Object DisplayName, DisplayVersion, Publisher, InstallDate, PSPath
                    }
                }
        }
    }
}

Add-Command "DISM online identity" {
    & dism.exe /English /Online /Get-CurrentEdition
    & dism.exe /English /Online /Get-Intl
}

Add-Command "DISM engine version and servicing packages" {
    & dism.exe /English /Get-Version
    & dism.exe /English /Online /Get-Packages
}

Add-Command "Installed hotfix inventory" {
    Get-HotFix | Sort-Object InstalledOn, HotFixID |
        Select-Object HotFixID, Description, InstalledOn, InstalledBy, Caption
}

function Add-FileEvidence {
    param([string]$Label, [string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return
    }
    Add-Command $Label {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            [PSCustomObject]@{ Path = $Path; Status = "missing" }
            return
        }
        $item = Get-Item -LiteralPath $Path
        $hash = Get-FileHash -LiteralPath $Path -Algorithm SHA256
        [PSCustomObject]@{
            Path = $item.FullName
            Length = $item.Length
            SHA256 = $hash.Hash
            LastWriteTimeUtc = $item.LastWriteTimeUtc
        }
        if ($Path -match "\.(wim|esd)$") {
            & dism.exe /English /Get-WimInfo /WimFile:$Path
        }
    }
}

Add-FileEvidence "Target WIM" $TargetWimPath
Add-FileEvidence "Boot WIM" $BootWimPath
Add-FileEvidence "Install WIM" $InstallWimPath

Add-Section "End of read-only report"
Add-Text ("completed-utc: " + [DateTime]::UtcNow.ToString("o"))
Write-Host ("Wrote " + $OutputPath)
