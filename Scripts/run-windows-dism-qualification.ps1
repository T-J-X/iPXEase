param(
    [Parameter(Mandatory = $true)]
    [string]$InputWimPath,
    [Parameter(Mandatory = $true)]
    [string]$OutputWimPath,
    [Parameter(Mandatory = $true)]
    [string]$DriverRoot,
    [Parameter(Mandatory = $true)]
    [string]$DriverManifestPath,
    [Parameter(Mandatory = $true)]
    [int]$ImageIndex,
    [Parameter(Mandatory = $true)]
    [string]$EvidenceRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

function Fail([string]$Message) {
    throw $Message
}

function Resolve-FullPath([string]$Path) {
    return [IO.Path]::GetFullPath((Resolve-Path -LiteralPath $Path -ErrorAction Stop).Path)
}

function Assert-Within([string]$Root, [string]$Candidate, [string]$Label) {
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $candidateFull = [IO.Path]::GetFullPath($Candidate)
    if (-not $candidateFull.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
        Fail "$Label is outside its approved root: $candidateFull"
    }
}

function Get-SHA256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Invoke-Dism([string[]]$Arguments, [string]$LogPath) {
    $display = ($Arguments | ForEach-Object {
        if ($_ -match "(?i)(password|credential|token|secret)") { "<redacted>" } else { $_ }
    }) -join " "
    Add-Content -LiteralPath $LogPath -Value ("`r`n> dism.exe " + $display)
    & dism.exe @Arguments 2>&1 | Tee-Object -FilePath $LogPath -Append
    if ($LASTEXITCODE -ne 0) {
        Fail "DISM failed with exit code $LASTEXITCODE: dism.exe $display"
    }
}

if (-not (Test-Path -LiteralPath $InputWimPath -PathType Leaf)) {
    Fail "Input WIM does not exist: $InputWimPath"
}
if (-not (Test-Path -LiteralPath $DriverRoot -PathType Container)) {
    Fail "Driver root does not exist: $DriverRoot"
}
if (-not (Test-Path -LiteralPath $DriverManifestPath -PathType Leaf)) {
    Fail "Driver manifest does not exist: $DriverManifestPath"
}

$inputFull = Resolve-FullPath $InputWimPath
$driverRootFull = Resolve-FullPath $DriverRoot
$manifestFull = Resolve-FullPath $DriverManifestPath
$evidenceFull = [IO.Path]::GetFullPath($EvidenceRoot)
$outputFull = [IO.Path]::GetFullPath($OutputWimPath)

if ($inputFull -eq $outputFull) {
    Fail "Output WIM must be a new derived artifact; refusing in-place servicing."
}
if (Test-Path -LiteralPath $outputFull) {
    Fail "Output WIM already exists; refusing to overwrite a derived artifact."
}
New-Item -ItemType Directory -Path $evidenceFull -Force | Out-Null
Assert-Within $evidenceFull $outputFull "Output WIM"

$logPath = Join-Path $evidenceFull "dism-servicing.log"
$manifestOut = Join-Path $evidenceFull "qualification-manifest.txt"
$mountPath = Join-Path $evidenceFull "mounted-image"
$inputHashBefore = Get-SHA256 $inputFull
$manifest = Get-Content -LiteralPath $manifestFull -Raw | ConvertFrom-Json

if ($manifest.schemaVersion -ne 1) {
    Fail "Unsupported driver manifest schemaVersion; expected 1."
}
if ($null -eq $manifest.packages -or @($manifest.packages).Count -eq 0) {
    Fail "Driver manifest contains no selected packages."
}

$selectedINFs = @()
foreach ($package in @($manifest.packages)) {
    if ([string]::IsNullOrWhiteSpace($package.infRelativePath)) {
        Fail "A selected package has no infRelativePath."
    }
    $infRelative = [string]$package.infRelativePath
    if ([IO.Path]::IsPathRooted($infRelative) -or $infRelative.Contains("..")) {
        Fail "Driver manifest contains an unsafe INF path: $infRelative"
    }
    $infFull = [IO.Path]::GetFullPath((Join-Path $driverRootFull $infRelative))
    Assert-Within $driverRootFull $infFull "Selected INF"
    if (-not (Test-Path -LiteralPath $infFull -PathType Leaf)) {
        Fail "Selected INF is missing: $infRelative"
    }
    $selectedINFs += $infFull

    foreach ($file in @($package.files)) {
        if ([string]::IsNullOrWhiteSpace($file.relativePath) -or
            [string]::IsNullOrWhiteSpace($file.sha256)) {
            Fail "Every selected package file requires relativePath and sha256."
        }
        $relative = [string]$file.relativePath
        if ([IO.Path]::IsPathRooted($relative) -or $relative.Contains("..")) {
            Fail "Driver manifest contains an unsafe payload path: $relative"
        }
        $payloadFull = [IO.Path]::GetFullPath((Join-Path $driverRootFull $relative))
        Assert-Within $driverRootFull $payloadFull "Driver payload"
        if (-not (Test-Path -LiteralPath $payloadFull -PathType Leaf)) {
            Fail "Selected driver payload is missing: $relative"
        }
        $actual = Get-SHA256 $payloadFull
        if ($actual -ne ([string]$file.sha256).ToLowerInvariant()) {
            Fail "Driver payload hash mismatch: $relative"
        }
    }
}

if (@($selectedINFs | Select-Object -Unique).Count -ne $selectedINFs.Count) {
    Fail "Driver manifest selects the same INF more than once."
}

$mountCreated = $false
$outputCreated = $false
$committed = $false
try {
    Set-Content -LiteralPath $logPath -Value "PXEase Windows DISM qualification (derived output only)"
    Add-Content -LiteralPath $logPath -Value ("input-wim: " + $inputFull)
    Add-Content -LiteralPath $logPath -Value ("input-sha256-before: " + $inputHashBefore)
    Add-Content -LiteralPath $logPath -Value ("driver-root: " + $driverRootFull)
    Add-Content -LiteralPath $logPath -Value ("driver-manifest: " + $manifestFull)
    Add-Content -LiteralPath $logPath -Value ("image-index: " + $ImageIndex)

    Invoke-Dism @("/English", "/Get-WimInfo", "/WimFile:$inputFull") $logPath
    New-Item -ItemType Directory -Path (Split-Path -Parent $outputFull) -Force | Out-Null
    Copy-Item -LiteralPath $inputFull -Destination $outputFull -ErrorAction Stop
    $outputCreated = $true
    $outputHashBefore = Get-SHA256 $outputFull
    if ($outputHashBefore -ne $inputHashBefore) {
        Fail "Derived output does not initially match the immutable input hash."
    }

    New-Item -ItemType Directory -Path $mountPath -Force | Out-Null
    Invoke-Dism @("/English", "/Mount-Wim", "/WimFile:$outputFull", "/Index:$ImageIndex", "/MountDir:$mountPath") $logPath
    $mountCreated = $true

    foreach ($infFull in $selectedINFs) {
        Invoke-Dism @("/English", "/Image:$mountPath", "/Add-Driver", "/Driver:$infFull", "/LogPath:$logPath") $logPath
    }
    Invoke-Dism @("/English", "/Image:$mountPath", "/Get-Drivers", "/All", "/Format:Table", "/LogPath:$logPath") $logPath
    Invoke-Dism @("/English", "/Unmount-Wim", "/MountDir:$mountPath", "/Commit", "/LogPath:$logPath") $logPath
    $mountCreated = $false
    $committed = $true

    $inputHashAfter = Get-SHA256 $inputFull
    if ($inputHashAfter -ne $inputHashBefore) {
        Fail "Immutable input WIM changed during servicing."
    }
    $outputHashAfter = Get-SHA256 $outputFull
    @(
        "result: PASS (servicing subset only)"
        "input-wim: $inputFull"
        "input-sha256-before: $inputHashBefore"
        "input-sha256-after: $inputHashAfter"
        "output-wim: $outputFull"
        "output-sha256-before: $outputHashBefore"
        "output-sha256-after: $outputHashAfter"
        "selected-inf-count: $($selectedINFs.Count)"
        "image-index: $ImageIndex"
        "log: $logPath"
    ) | Set-Content -LiteralPath $manifestOut
} catch {
    Add-Content -LiteralPath $logPath -Value ("FAILURE: " + $_.Exception.Message)
    throw
} finally {
    if ($mountCreated -and (Test-Path -LiteralPath $mountPath)) {
        try {
            & dism.exe /English /Unmount-Wim /MountDir:$mountPath /Discard /LogPath:$logPath 2>&1 |
                Tee-Object -FilePath $logPath -Append | Out-Null
        } catch {
            Add-Content -LiteralPath $logPath -Value ("cleanup-error: " + $_.Exception.Message)
        }
    }
    if (-not $committed -and $outputCreated -and (Test-Path -LiteralPath $outputFull)) {
        Remove-Item -LiteralPath $outputFull -Force -ErrorAction SilentlyContinue
        Add-Content -LiteralPath $logPath -Value "rollback: removed newly-created derived output"
    }
    if (Test-Path -LiteralPath $mountPath) {
        Remove-Item -LiteralPath $mountPath -Recurse -Force -ErrorAction SilentlyContinue
    }
}
