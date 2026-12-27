# Read-only verification of the two already-built QDone 1.0.1 release APKs, never installs them.
param(
    [Parameter(Mandatory=$true)][string]$Directory,
    [string]$ExpectedCertSha256 = ''
)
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
function Resolve-Python {
    foreach ($name in @('python3', 'python')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd -and $cmd.Source -notlike '*\WindowsApps\*') {
            & $cmd.Source -c 'import sys' 2>$null
            if ($LASTEXITCODE -eq 0) { return $cmd.Source }
        }
    }
    $fallback = Join-Path $env:USERPROFILE '.local\bin\python3.11.exe'
    if (Test-Path -LiteralPath $fallback -PathType Leaf) { return $fallback }
    throw 'Python 3 is required for inspect-apk.py.'
}
$py = Resolve-Python
$inspect = Join-Path $PSScriptRoot 'inspect-apk.py'
$abiSets = [ordered]@{'universal'='armeabi-v7a,arm64-v8a,x86_64'; 'arm64-v8a'='arm64-v8a'}
# Flutter 3.38.4 adds 2000 to the base versionCode for the arm64-v8a split.
$versionCodes = @{'universal'=64; 'arm64-v8a'=2064}
$expected = $ExpectedCertSha256.Replace(':', '').Trim().ToLowerInvariant()
if ($expected -and $expected -notmatch '^[0-9a-f]{64}$') { throw 'ExpectedCertSha256 must be 64 hex digits.' }
$referenceFingerprint = $null
$forbidden = @('model.int8.onnx', 'tokenizer.json', 'contract.json', 'BASE_MODEL_CARD.md', 'manifest.txt', 'manifest.sig')
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($label in $abiSets.Keys) {
    $file = Join-Path $root "QDone-1.0.1-${label}.apk"
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $label APK." }
    $output = & $signer verify --verbose --print-certs $file
    if ($LASTEXITCODE -ne 0) { throw "Signature verification failed: $label." }
    $match = [regex]::Match(($output -join "`n"), '(?im)^Signer #1 certificate SHA-256 digest:\s*([a-f0-9]{64})\s*$')
    if (-not $match.Success) { throw "Could not read the public signing fingerprint: $label." }
    $fingerprint = $match.Groups[1].Value.ToLowerInvariant()
    if ($referenceFingerprint -and ($referenceFingerprint -ne $fingerprint)) { throw 'APK signatures differ.' }
    $referenceFingerprint = $fingerprint
    $json = (& $py $inspect $file --expect-id com.volkoweb.qdone --expect-name 1.0.1 --expect-code $versionCodes[$label] --expect-abis $abiSets[$label] --require-aot --require-offline) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "ID, version, native libraries or ABI check failed: $label." }
    $meta = $json | ConvertFrom-Json
    if ($meta.label -ne 'QDone') { throw "Unexpected app label for ${label}: $($meta.label)" }
    if (-not $meta.aliasLabels) { throw "Missing launcher labels for $label." }
    foreach ($aliasLabel in @($meta.aliasLabels)) {
        if ($aliasLabel -ne 'QDone') { throw "Unexpected launcher label for ${label}: $aliasLabel" }
    }
    foreach ($abi in $abiSets[$label].Split(',')) {
        $prop = $meta.nativeLibraries.PSObject.Properties[$abi]
        if (-not $prop) { throw "Missing ABI inventory for $abi ($label)." }
        $libs = @($prop.Value)
        foreach ($required in @('libapp.so', 'libflutter.so', 'libsqlite3.so', 'libonnxruntime.so', 'libonnxruntime4j_jni.so')) {
            if ($libs -notcontains $required) { throw "Missing $required for $abi ($label)." }
        }
    }
    $zip = [System.IO.Compression.ZipFile]::OpenRead($file)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -match '(?i)\.(onnx|qkeeper)$' -or $forbidden -contains $entry.Name) {
                throw "Forbidden model or key asset in ${label}: $($entry.FullName)"
            }
        }
    } finally { $zip.Dispose() }
}
if ($expected -and $referenceFingerprint -ne $expected) {
    throw "Signing certificate SHA-256 is $referenceFingerprint, expected $expected."
}
Write-Output "Verified two QDone 1.0.1 release APKs. Signing certificate SHA-256: $referenceFingerprint"
