# Authored regression fixtures; no worker endpoint/key invoked. Root owns runs.
$ErrorActionPreference='Stop'
Add-Type -LiteralPath (Join-Path $PSHOME 'System.Security.Cryptography.Pkcs.dll')
$workerReferences=@(
    (Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' -File | ForEach-Object FullName)
    [System.Management.Automation.PSObject].Assembly.Location
    [Security.Cryptography.Pkcs.SignedCms].Assembly.Location
) | Select-Object -Unique
Add-Type -Path @((Join-Path $PSScriptRoot 'WindowsServicingWorker.cs'),(Join-Path $PSScriptRoot 'WindowsDriverSourceExtractionWorker.cs'),(Join-Path $PSScriptRoot 'WindowsDriverSourceExtractionWorker.Fixtures.cs')) -ReferencedAssemblies $workerReferences
function Assert-True([bool]$value,[string]$message){if(-not $value){throw $message}}
function Assert-Rejected([scriptblock]$body,[string]$message){$rejected=$false;try{& $body}catch{$rejected=$true};Assert-True $rejected $message}
foreach($name in @('../escape.sys','/absolute.sys','C:/absolute.sys','a/../b.sys','a//b.sys','CON.sys','COM1.sys','COM¹.sys','a/driver.sys:stream','driver.sys.','folder /driver.sys','a\..\x.sys')) {
    Assert-Rejected {[IPXease.Servicing.ArchivePolicy]::Name($name,$false)} ('Unsafe member accepted: '+$name)
}
Assert-True ([IPXease.Servicing.ArchivePolicy]::Name('package\driver.sys',$false) -ceq 'package/driver.sys') 'CAB Windows separators not canonicalized.'
$request=[IPXease.Servicing.ExtractionFixtures]::Request(4096)
$policy=[IPXease.Servicing.ArchivePolicy]::new($request)
$first=[IPXease.Servicing.ArchiveMember]::new();$first.relativePath='driver.sys';$first.expandedBytes=8;$first.compressedBytes=8
$policy.Add($first,$true)
$collision=[IPXease.Servicing.ArchiveMember]::new();$collision.relativePath='DRIVER.SYS';$collision.expandedBytes=8;$collision.compressedBytes=8
Assert-Rejected {$policy.Add($collision,$true)} 'Case-fold collision was admitted.'
$ancestor=[IPXease.Servicing.ArchiveMember]::new();$ancestor.relativePath='driver.sys/child';$ancestor.expandedBytes=8;$ancestor.compressedBytes=8
Assert-Rejected {$policy.Add($ancestor,$true)} 'A file became an ancestor directory.'
$bomb=[IPXease.Servicing.ArchiveMember]::new();$bomb.relativePath='bomb.bin';$bomb.expandedBytes=101;$bomb.compressedBytes=1
Assert-Rejected {([IPXease.Servicing.ArchivePolicy]::new($request)).Add($bomb,$true)} 'Compression-ratio overflow admitted.'
Assert-Rejected {$policy.CheckWritten($first,9)} 'Streaming overrun admitted.'
$limit=[IPXease.Servicing.ExtractionFixtures]::Request(4096);$limit.maximumFiles=1
$countPolicy=[IPXease.Servicing.ArchivePolicy]::new($limit);$countPolicy.Add($first,$true)
$second=[IPXease.Servicing.ArchiveMember]::new();$second.relativePath='second.sys';$second.expandedBytes=8;$second.compressedBytes=8
Assert-Rejected {$countPolicy.Add($second,$true)} 'File-count overflow admitted.'
$crcBytes=[Text.Encoding]::ASCII.GetBytes('123456789')
$crc=[IPXease.Servicing.ArchiveCRC32]::Update([uint32]::MaxValue,$crcBytes,$crcBytes.Length) -bxor [uint32]::MaxValue
Assert-True ($crc -eq [uint32]3421780262) 'Known IEEE CRC32 vector failed.'
$zip=[IPXease.Servicing.ExtractionFixtures]::ZIP([string[]]@('driver.inf','driver.sys'),$false)
$zipRequest=[IPXease.Servicing.ExtractionFixtures]::Request($zip.Length)
$stream=[IO.MemoryStream]::new($zip,$false)
try {Assert-True ([IPXease.Servicing.BoundedZIP]::Inspect($stream,$zipRequest).Count -eq 2) 'Ordinary ZIP preflight rejected.'} finally {$stream.Dispose()}
$badZips=@(
    ([IPXease.Servicing.ExtractionFixtures]::ZIP([string[]]@('../escape.sys'),$false)),
    ([IPXease.Servicing.ExtractionFixtures]::ZIP([string[]]@('driver.sys','DRIVER.SYS'),$false)),
    ([IPXease.Servicing.ExtractionFixtures]::ZIP([string[]]@('link.sys'),$true)),
    ([IPXease.Servicing.ExtractionFixtures]::CorruptZIPCentral($zip,$true,$false,$false)),
    ([IPXease.Servicing.ExtractionFixtures]::CorruptZIPCentral($zip,$false,$true,$false)),
    ([IPXease.Servicing.ExtractionFixtures]::CorruptZIPCentral($zip,$false,$false,$true))
)
foreach($badZip in $badZips) {
    $badRequest=[IPXease.Servicing.ExtractionFixtures]::Request($badZip.Length);$badStream=[IO.MemoryStream]::new([byte[]]$badZip,$false)
    try {Assert-Rejected {[IPXease.Servicing.BoundedZIP]::Inspect($badStream,$badRequest)} 'Malformed/unsafe ZIP passed raw preflight.'} finally {$badStream.Dispose()}
}
# Exact production architecture-component classification; no native INF read.
foreach($token in @('NTamd64','ntAMD64.10.0...26100')) {
    Assert-True ([IPXease.Servicing.INFInventoryPolicy]::IsX64Decoration($token)) 'Valid x64 architecture boundary rejected.'
    [IPXease.Servicing.INFInventoryPolicy]::RequireNoMalformedX64Decoration($token)
}
foreach($token in @('NTamd64evil','NTamd64evil.10.0','NTamd64:10','NTamd64_10')) {
    Assert-True (-not [IPXease.Servicing.INFInventoryPolicy]::IsX64Decoration($token)) 'Malformed x64 architecture prefix was classified as x64.'
    Assert-Rejected {[IPXease.Servicing.INFInventoryPolicy]::RequireNoMalformedX64Decoration($token)} 'Malformed declaration silently disappeared beside a valid x64 token.'
}
foreach($token in @('CatalogFile.NTamd64','catalogfile.ntAMD64.10.0')) {
    Assert-True ([IPXease.Servicing.INFInventoryPolicy]::IsX64CatalogKey($token)) 'Valid x64 catalog architecture boundary rejected.'
    [IPXease.Servicing.INFInventoryPolicy]::RequireNoMalformedX64CatalogKey($token)
}
foreach($token in @('CatalogFile.NTamd64evil','CatalogFile.NTamd64evil.10.0','CatalogFile.NTamd64:10')) {
    Assert-True (-not [IPXease.Servicing.INFInventoryPolicy]::IsX64CatalogKey($token)) 'Malformed x64 catalog prefix was classified as x64.'
    Assert-Rejected {[IPXease.Servicing.INFInventoryPolicy]::RequireNoMalformedX64CatalogKey($token)} 'Malformed catalog silently disappeared beside a generic catalog.'
}
Assert-True (-not [IPXease.Servicing.INFInventoryPolicy]::IsX64Decoration('NTarm64')) 'Other architecture was classified as x64.'
Assert-True (-not [IPXease.Servicing.INFInventoryPolicy]::IsX64CatalogKey('CatalogFile')) 'Generic CAT key was classified as decorated x64.'
Write-Output 'PASS: portable exact INF architecture-token boundaries only; no SetupAPI or worker endpoint was invoked.'
Write-Output 'PASS: portable archive policy, CRC and raw ZIP fixtures only; no Windows worker was invoked.'
if(-not $IsWindows){throw 'Windows streaming/CAB/SetupAPI/endpoint checks NOT_RUN on this host.'}
$config=Get-Content -LiteralPath 'C:\ProgramData\IPXease\Servicing\worker-config.json' -Raw | ConvertFrom-Json
[IPXease.Servicing.ExtractionFixtures]::WindowsOwnedFixtures($config.cabinetDLLSHA256)
Write-Output 'PASS: protected disposable ZIP/CAB byte and preflight fixtures. Endpoint/key/DISM/SSH tests NOT_RUN.'
