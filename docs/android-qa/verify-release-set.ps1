# Read-only verification of the four already-built Preview APKs, never installs them.
param([Parameter(Mandatory=$true)][string]$Directory)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path $Directory).Path
$sdk = $env:ANDROID_SDK_ROOT
if (-not $sdk) { $sdk = $env:ANDROID_HOME }
if (-not $sdk) { throw 'Set ANDROID_SDK_ROOT.' }
$signer = $env:APKSIGNER
if (-not $signer) {
    $signer = Get-ChildItem (Join-Path $sdk 'build-tools') -Filter 'apksigner.bat' -Recurse -File |
         Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $signer -or -not (Test-Path -LiteralPath $signer -PathType Leaf)) { throw 'No apksigner.bat found.' }
$py = Get-Command python -ErrorAction SilentlyContinue
if (-not $py) { $py = Get-Command python3 -ErrorAction Stop }
$inspect = Join-Path $PSScriptRoot 'inspect-apk.py'
$prefix = 'QDone-0.6-Preview.11'
$abiSets = [ordered]@{'universal'='armeabi-v7a,arm64-v8a,x86_64'; 'arm64-v8a'='arm64-v8a'; 'armeabi-v7a'='armeabi-v7a'; 'x86_64'='x86_64'}
# Flutter 3.38.4 offsets split codes by ABI ID × 1000.
$versionCodes = @{'universal'=2067; 'arm64-v8a'=4067; 'armeabi-v7a'=3067; 'x86_64'=6067}
$referenceFingerprint = $null
foreach ($label in $abiSets.Keys) {
    $file = Join-Path $root "${prefix}-${label}.apk"
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $label." }
    $output = & $signer verify --verbose --print-certs $file
    if ($LASTEXITCODE -ne 0) { throw "Signature verification failed: $label." }
    $match = [regex]::Match(($output -join "`n"), '(?im)^Signer #1 certificate SHA-256 digest:\s*([a-f0-9]{64})\s*$')
    if (-not $match.Success) { throw "Could not read the public signing fingerprint: $label." }
    $fingerprint = $match.Groups[1].Value.ToLowerInvariant()
    if ($referenceFingerprint -and ($referenceFingerprint -ne $fingerprint)) { throw 'APK signatures differ.' }
    $referenceFingerprint = $fingerprint
    & $py.Source $inspect $file --expect-id com.volkoweb.qdone.preview.v3 --expect-name 0.6.0-preview.11 --expect-code $versionCodes[$label] --expect-abis $abiSets[$label] --require-aot --require-offline
    if ($LASTEXITCODE -ne 0) { throw "ID, version, native libraries or ABI check failed: $label." }
}
Write-Output "Verified four Preview APKs. Signing certificate SHA-256: $referenceFingerprint"
