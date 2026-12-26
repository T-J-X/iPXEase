#requires -Version 7.4
# Source-only unit fixtures. NOT_RUN. This script neither installs a key/worker
# nor calls servicing actions, DISM, SignTool, network or production job storage.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
Add-Type -LiteralPath (Join-Path $PSHOME 'System.Security.Cryptography.Pkcs.dll')
$workerReferences = @(
    (Get-ChildItem -LiteralPath (Join-Path $PSHOME 'ref') -Filter '*.dll' -File | ForEach-Object FullName)
    [System.Management.Automation.PSObject].Assembly.Location
    [Security.Cryptography.Pkcs.SignedCms].Assembly.Location
) | Select-Object -Unique
Add-Type -Path (Join-Path $PSScriptRoot 'WindowsServicingWorker.cs') -ReferencedAssemblies $workerReferences
function Assert-True([bool]$value,[string]$message) { if(-not $value){throw $message} }
function Assert-Rejected([scriptblock]$action,[string]$message) {
    $rejected=$false
    try { & $action | Out-Null } catch { $rejected=$true }
    Assert-True $rejected $message
}
function Canonical([string]$json) {
    $document=[Text.Json.JsonDocument]::Parse($json)
    try { return [Text.Encoding]::UTF8.GetString([IPXease.Servicing.Wire]::Canonical($document.RootElement)) }
    finally {$document.Dispose()}
}
Assert-True ((Canonical '{"z":1,"a":"snow 雪 / quote \" slash \\","b":[true,null,2]}') -ceq
    '{"a":"snow 雪 / quote \" slash \\","b":[true,null,2],"z":1}') 'Canonical Unicode/slash/array encoding changed.'
Assert-True ((Canonical '{"value":"\b\f\n\r\t\u0001"}') -ceq '{"value":"\b\f\n\r\t\u0001"}') 'Control escaping changed.'
Assert-True ((Canonical '{"a":18446744073709551615}') -ceq '{"a":18446744073709551615}') 'UInt64 precision was lost.'
Assert-Rejected {Canonical '{"a":1,"a":2}'} 'Duplicate signed keys were accepted.'
Assert-Rejected {Canonical '{"a":1.5}'} 'Noninteger wire numbers were accepted.'
Assert-True ([IPXease.Servicing.Wire]::ID('4fb5c8ca-19d7-44cd-b1fb-825d2e722d01') -ceq '4FB5C8CA-19D7-44CD-B1FB-825D2E722D01') 'Swift UUID framing changed.'
Assert-Rejected {[IPXease.Servicing.Wire]::ID('00000000-0000-0000-0000-000000000000')} 'A zero nonce was accepted.'
Assert-Rejected {[IPXease.Servicing.Wire]::ID('id; command')} 'Command-like identity was accepted.'
Assert-True ([IPXease.Servicing.Wire]::IsDigest(('a'*64))) 'A valid lowercase digest was rejected.'
Assert-True (-not [IPXease.Servicing.Wire]::IsDigest(('A'*64))) 'Noncanonical digest was accepted.'

Assert-True ([IPXease.Servicing.Wire]::ServicingInputPath(0,'input.wim') -ceq 'input.wim') 'The original WIM route changed.'
Assert-True ([IPXease.Servicing.Wire]::ServicingInputPath(1,'input.wim') -ceq 'drivers/input.wim') 'A driver filename aliased the original WIM namespace.'
Assert-True ([IPXease.Servicing.Wire]::ServicingInputPath(2,'Intel/iaStorVD.inf') -ceq 'drivers/Intel/iaStorVD.inf') 'A driver input escaped its role namespace.'
Assert-Rejected {[IPXease.Servicing.Wire]::ServicingInputPath(0,'driver.inf')} 'An arbitrary driver was accepted as the original input role.'
Assert-Rejected {[IPXease.Servicing.Wire]::ServicingInputPath(-1,'input.wim')} 'A negative input role was accepted.'

# Actual guard policy rejects delete-child, including on a create-permitting
# ProgramData parent; an inherit-only ACE does not govern the current object.
$none=[Security.AccessControl.PropagationFlags]::None
$inherit=[Security.AccessControl.PropagationFlags]::InheritOnly
$deleteChild=[Security.AccessControl.FileSystemRights]::DeleteSubdirectoriesAndFiles
Assert-True ([IPXease.Servicing.Wire]::MutatesGuardedPath($deleteChild,$none,$false)) 'Untrusted delete-child authority passed the protected root.'
Assert-True ([IPXease.Servicing.Wire]::MutatesGuardedPath($deleteChild,$none,$true)) 'Untrusted delete-child authority passed ProgramData.'
Assert-True (-not [IPXease.Servicing.Wire]::MutatesGuardedPath([Security.AccessControl.FileSystemRights]::CreateDirectories,$none,$true)) 'Unrelated ProgramData child creation was treated as existing-child replacement.'
Assert-True (-not [IPXease.Servicing.Wire]::MutatesGuardedPath([Security.AccessControl.FileSystemRights]::FullControl,$inherit,$false)) 'Inherit-only authority was treated as effective on the current object.'

$lifetime=[IPXease.Servicing.DismLifetimePolicy]::new()
$lifetime.RequireActive()
Assert-Rejected {$lifetime.Shutdown([Action]{throw 'injected native shutdown failure'})} 'A failed DISM shutdown was reported closed.'
Assert-True (-not $lifetime.CanReleaseLibrary) 'A failed shutdown permitted DLL release.'
Assert-Rejected {$lifetime.RequireActive()} 'Cached API delegates remained usable after uncertain shutdown.'
Assert-Rejected {$lifetime.Shutdown([Action]{})} 'A repeated call erased uncertain shutdown ownership.'
$closed=[IPXease.Servicing.DismLifetimePolicy]::new()
$closed.Shutdown([Action]{})
Assert-True $closed.CanReleaseLibrary 'Successful shutdown did not allow release.'
Assert-Rejected {$closed.RequireActive()} 'Closed delegates remained usable.'

$sourceScope=[Text.Json.JsonDocument]::Parse('{"sourceImageSHA256":"'+('a'*64)+'","sourceImageByteCount":8589934592,"sourceProfileRevision":7}')
try {[IPXease.Servicing.Wire]::RequireSourceImageBinding($sourceScope.RootElement)} finally {$sourceScope.Dispose()}
foreach($badBinding in @(
    ('{"sourceImageSHA256":"bad","sourceImageByteCount":1,"sourceProfileRevision":1}'),
    ('{"sourceImageSHA256":"'+('a'*64)+'","sourceImageByteCount":0,"sourceProfileRevision":1}'),
    ('{"sourceImageSHA256":"'+('a'*64)+'","sourceImageByteCount":68719476737,"sourceProfileRevision":1}'),
    ('{"sourceImageSHA256":"'+('a'*64)+'","sourceImageByteCount":1,"sourceProfileRevision":0}'),
    ('{"sourceImageSHA256":"'+('a'*64)+'","sourceImageByteCount":1,"sourceProfileRevision":9223372036854775808}')
)) {
    $scopeFixture=[Text.Json.JsonDocument]::Parse($badBinding)
    try {Assert-Rejected {[IPXease.Servicing.Wire]::RequireSourceImageBinding($scopeFixture.RootElement)} 'Invalid original ISO/profile identity bounds passed.'}
    finally {$scopeFixture.Dispose()}
}

# Pure production stack-binding regression. No Windows API, machine identity,
# key or worker endpoint is invoked by these context drift checks.
$stack=[Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
foreach($key in @('hostOSBuild','hostArchitecture','targetArchitecture','adkVersion','winPEVersion','dismVersion',
                  'dismExecutableSHA256','dismAPISHA256','signToolSHA256','patchEvidenceSHA256','compatibilityReviewSHA256')) {
    $stack.Add($key, $(if($key.EndsWith('SHA256')){'a'*64}else{'exact-reviewed-value'}))
}
$stackJson=[Text.Json.JsonSerializer]::Serialize([object]$stack, $stack.GetType(), [Text.Json.JsonSerializerOptions]$null)
$authenticated=[Text.Json.JsonDocument]::Parse($stackJson)
try {
    [IPXease.Servicing.Wire]::RequireAuthenticatedStack($authenticated.RootElement,$stack)
    foreach($changed in @('hostOSBuild','adkVersion','winPEVersion','dismVersion','dismExecutableSHA256',
                         'dismAPISHA256','signToolSHA256','patchEvidenceSHA256','compatibilityReviewSHA256')) {
        $drift=[Collections.Generic.Dictionary[string,string]]::new($stack,[StringComparer]::Ordinal)
        $drift[$changed]=$(if($changed.EndsWith('SHA256')){'b'*64}else{'newly-reviewed-value'})
        Assert-Rejected {[IPXease.Servicing.Wire]::RequireAuthenticatedStack($authenticated.RootElement,$drift)} ('Authenticated stack drift passed: '+$changed)
    }
} finally {$authenticated.Dispose()}

if(-not $IsWindows){throw 'CNG and Windows path fixtures require Windows; canonical cases alone do not qualify the worker.'}
$paths=[IPXease.Servicing.Worker].Assembly.GetType('IPXease.Servicing.Paths',$true)
$relative=$paths.GetMethod('ValidateRelative',[Reflection.BindingFlags]'Public,Static')
foreach($unsafePath in @('../driver.inf','a/../driver.inf','a\driver.inf','C:/driver.inf','/driver.inf','driver.inf:stream',
                         'CON.inf','nul.sys','COM1.dll','Lpt9.cat','a./driver.inf','a /driver.inf','a//driver.inf','a/*')) {
    $selected=$unsafePath
    Assert-Rejected {$relative.Invoke($null,@($selected))} ('Unsafe driver path was accepted: '+$selected)
}
$relative.Invoke($null,@('Intel/RstMwEventLogMsg.dll')) | Out-Null

# Ephemeral keys only; no private key is persisted/exported. Exact PKCS#1 public
# framing and PSS signatures are independently verified, including bad payload,
# wrong key and PKCS#1 v1.5 padding rather than relying on a .verified field.
$rsa=[Security.Cryptography.RSACng]::new(3072)
$other=[Security.Cryptography.RSACng]::new(3072)
$verification=[Security.Cryptography.RSA]::Create()
try {
    $public=$rsa.ExportRSAPublicKey()
    $read=0
    $verification.ImportRSAPublicKey($public,[ref]$read)
    Assert-True ($read -eq $public.Length -and $verification.KeySize -eq 3072) 'Public key is not exact PKCS#1 RSA3072.'
    $payload=[Text.Encoding]::UTF8.GetBytes('{"challenge":{"jobID":"4FB5C8CA-19D7-44CD-B1FB-825D2E722D01","manifestSHA256":"'+('a'*64)+'","nonce":"EDAB9B68-F34E-4A5F-9EAF-18B418F9AA79"},"disposition":"failed","processExitCode":1,"activeMountCount":0}')
    $pss=[Security.Cryptography.RSASignaturePadding]::Pss
    $hash=[Security.Cryptography.HashAlgorithmName]::SHA256
    $signature=$rsa.SignData($payload,$hash,$pss)
    Assert-True ($signature.Length -eq 384 -and $verification.VerifyData($payload,$signature,$hash,$pss)) 'PSS signature cannot be independently verified.'
    $tampered=[byte[]]$payload.Clone();$tampered[0]=91
    Assert-True (-not $verification.VerifyData($tampered,$signature,$hash,$pss)) 'Tampered payload passed.'
    Assert-True (-not $verification.VerifyData($payload,$other.SignData($payload,$hash,$pss),$hash,$pss)) 'An unenrolled key passed.'
    Assert-True (-not $verification.VerifyData($payload,$rsa.SignData($payload,$hash,[Security.Cryptography.RSASignaturePadding]::Pkcs1),$hash,$pss)) 'Wrong RSA padding passed.'
} finally {$rsa.Dispose();$other.Dispose();$verification.Dispose()}
[Console]::Out.WriteLine('PASS: bounded wire, identity, path and ephemeral RSA unit fixtures. Servicing/process/mount/remote execution NOT_RUN.')
