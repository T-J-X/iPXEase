#requires -Version 7.4
# Fixed, independently provisioned Windows endpoint. Never install it through a
# manifest or relax execution policy to run it. See WindowsServicingWorker.README.md.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Authenticate','Extract','Cancel','Completion')][string]$Action,
    [Parameter(Mandatory)][ValidatePattern('^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$')][string]$JobID,
    [Parameter(Mandatory)][ValidatePattern('^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$')][string]$Nonce,
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$ManifestSHA256
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try {
    if (-not $IsWindows -or -not [Environment]::Is64BitProcess -or
        [Environment]::Version.Major -lt 8) { throw 'An x64 Windows PowerShell 7.4 or newer .NET 8 host is required.' }
    $workerRoot = 'C:\ProgramData\IPXease\Servicing'
    if ($PSCommandPath -cne "$workerRoot\WindowsDriverSourceExtractionWorker.ps1") { throw 'The fixed worker path is required.' }
    # The fixed root is provisioned with protected ACLs. Check it before parsing
    # config or compiling adjacent code; a job cannot choose another source file.
    $trustedSIDs = @('S-1-5-18','S-1-5-32-544', [Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
    foreach ($path in @('C:\ProgramData','C:\ProgramData\IPXease',$workerRoot,
                       "$workerRoot\worker-config.json",$PSCommandPath,"$workerRoot\WindowsServicingWorker.cs","$workerRoot\WindowsDriverSourceExtractionWorker.cs")) {
        $item = Get-Item -LiteralPath $path -Force
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'A worker path contains a reparse point.' }
        $acl = Get-Acl -LiteralPath $path
        $ownerSID = $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value
        if ($ownerSID -notin $trustedSIDs) { throw 'The worker path owner is not trusted.' }
        foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
            # ProgramData may allow users to create unrelated directories. Its
            # existing protected IPXease child has the stricter mutation boundary.
            if (($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -ne 0) { continue }
            $mutation = [Security.AccessControl.FileSystemRights]::Delete -bor [Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles -bor
                        [Security.AccessControl.FileSystemRights]::ChangePermissions -bor [Security.AccessControl.FileSystemRights]::TakeOwnership
            if ($path -cne 'C:\ProgramData') { $mutation = $mutation -bor [Security.AccessControl.FileSystemRights]::Write }
            if ($rule.AccessControlType -eq 'Allow' -and ($rule.FileSystemRights -band $mutation) -ne 0 -and
                $rule.IdentityReference.Value -notin $trustedSIDs) { throw 'An untrusted principal can change the worker path.' }
        }
    }
    $config = Get-Content -LiteralPath "$workerRoot\worker-config.json" -Raw | ConvertFrom-Json
    if ((Get-FileHash -LiteralPath $PSCommandPath -Algorithm SHA256).Hash.ToLowerInvariant() -cne $config.extractionScriptSHA256 -or
        (Get-FileHash -LiteralPath "$workerRoot\WindowsServicingWorker.cs" -Algorithm SHA256).Hash.ToLowerInvariant() -cne $config.workerSourceSHA256) {
        throw 'The provisioned worker source pins do not match.'
    }
    if ((Get-FileHash -LiteralPath "$workerRoot\WindowsDriverSourceExtractionWorker.cs" -Algorithm SHA256).Hash.ToLowerInvariant() -cne $config.extractionSourceSHA256) {
        throw 'The extraction source pin does not match.'
    }
    # Explicit references replace Add-Type defaults. Retain the complete
    # official PowerShell reference pack and add the shipped CMS assembly.
    # Paths derive from the installed runtime, never request/manifest content.
    Add-Type -LiteralPath (Join-Path $PSHOME 'System.Security.Cryptography.Pkcs.dll')
    $workerReferences = @(
        (Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' -File | ForEach-Object FullName)
        [System.Management.Automation.PSObject].Assembly.Location
        [Security.Cryptography.Pkcs.SignedCms].Assembly.Location
    ) | Select-Object -Unique
    Add-Type -Path @("$workerRoot\WindowsServicingWorker.cs", "$workerRoot\WindowsDriverSourceExtractionWorker.cs") -ReferencedAssemblies $workerReferences
    $response = [IPXease.Servicing.DriverSourceExtractionWorker]::Execute($Action,$JobID,$Nonce,$ManifestSHA256)
    # The only stdout item is the compact base64 envelope consumed by the native
    # adapter. Diagnostics are stderr; a transport failure is never completion.
    [Console]::Out.WriteLine($response)
    exit 0
} catch {
    [Console]::Error.WriteLine('IPXease servicing worker: ' + $_.Exception.Message)
    exit 1
}
