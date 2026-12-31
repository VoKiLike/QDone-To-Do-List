# Read-only verification of the two QBiX production release APKs, never installs them.
param(
    [Parameter(Mandatory=$true)][string]$Directory,
    [Parameter(Mandatory=$true)][ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+$')][string]$Version,
    [Parameter(Mandatory=$true)][ValidateRange(1,2099997999)][int]$BaseCode,
    [string]$ExpectedCertSha256 = '48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631'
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
$versionCodes = @{'universal'=$BaseCode; 'arm64-v8a'=($BaseCode + 2000)}
if ($versionCodes['arm64-v8a'] -le $versionCodes['universal']) { throw 'ARM64 versionCode must be higher than Universal for upgrades.' }
$expected = $ExpectedCertSha256.Replace(':', '').Trim().ToLowerInvariant()
if ($expected -notmatch '^[0-9a-f]{64}$') { throw 'ExpectedCertSha256 must be 64 hex digits.' }
$referenceFingerprint = $null
$forbidden = @('model.int8.onnx', 'tokenizer.json', 'contract.json', 'BASE_MODEL_CARD.md', 'manifest.txt', 'manifest.sig')
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach ($label in $abiSets.Keys) {
    $file = Join-Path $root "QDone-${Version}-${label}.apk"
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing $label APK." }
    $output = & $signer verify --verbose --print-certs $file
    if ($LASTEXITCODE -ne 0) { throw "Signature verification failed: $label." }
    $match = [regex]::Match(($output -join "`n"), '(?im)^Signer #1 certificate SHA-256 digest:\s*([a-f0-9]{64})\s*$')
    if (-not $match.Success) { throw "Could not read the public signing fingerprint: $label." }
    $fingerprint = $match.Groups[1].Value.ToLowerInvariant()
    if ($referenceFingerprint -and ($referenceFingerprint -ne $fingerprint)) { throw 'APK signatures differ.' }
    $referenceFingerprint = $fingerprint
    $networkArgs = @()
    if ([version]$Version -lt [version]'1.0.8') { $networkArgs = @('--require-offline') }
    $json = (& $py $inspect $file --expect-id com.qbix.qdone --expect-name $Version --expect-code $versionCodes[$label] --expect-abis $abiSets[$label] --require-aot @networkArgs) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "ID, version, native libraries or ABI check failed: $label." }
    $meta = $json | ConvertFrom-Json
    $permissions = @($meta.declaredPermissions)
    # Historic releases through 1.0.7 prohibit networking; 1.0.8+ add explicit model transfer.
    if ([version]$Version -ge [version]'1.0.8') {
        if ($permissions -notcontains 'android.permission.INTERNET') { throw "Missing model download permission for $label." }
    }
    if ($permissions -contains 'android.permission.REQUEST_INSTALL_PACKAGES') { throw "Forbidden package installer permission for $label." }
    if ($permissions -contains 'android.permission.SYSTEM_ALERT_WINDOW') { throw "Forbidden SYSTEM_ALERT_WINDOW permission for $label." }
    if ($permissions -notcontains 'android.permission.RECORD_AUDIO') { throw "Missing RECORD_AUDIO permission for $label." }
    if ($meta.label -ne 'QDone') { throw "Unexpected app label for ${label}: $($meta.label)" }
    if ($meta.minSdkVersion -ne 24 -or $meta.targetSdkVersion -ne 36) {
        throw "Unexpected Android SDK bounds for $label."
    }
    # These are implementation class names, not the APK's applicationId.
    $nativePrefix = 'com.volkoweb.qdone.'
    $expectedAliases = @('Original', 'Inverse', 'Winter', 'Accent', 'CubeBlack', 'CubeWhite') |
        ForEach-Object { "${nativePrefix}Launcher$_" }
    if (@($meta.launcherAliases).Count -ne 6 -or (Compare-Object @($expectedAliases) @($meta.launcherAliases))) {
        throw "Unexpected launcher alias inventory for $label."
    }
    foreach ($component in @('MainActivity', 'WidgetRowActionActivity')) {
        if (@($meta.components.activity) -notcontains "$nativePrefix$component") { throw "Missing activity for $label`: $component" }
    }
    if (@($meta.components.service) -notcontains "${nativePrefix}QDoneWidgetRowsService") { throw "Missing widget service for $label." }
    foreach ($component in @('QDoneWidgetProvider', 'WidgetClockReceiver', 'QDoneScheduleRepairReceiver')) {
        if (@($meta.components.receiver) -notcontains "$nativePrefix$component") { throw "Missing receiver for $label`: $component" }
    }
    if (-not $meta.aliasLabels) { throw "Missing launcher labels for $label." }
    foreach ($aliasLabel in @($meta.aliasLabels)) {
        if ($aliasLabel -ne 'QDone') { throw "Unexpected launcher label for ${label}: $aliasLabel" }
    }
    foreach ($abi in $abiSets[$label].Split(',')) {
        $prop = $meta.nativeLibraries.PSObject.Properties[$abi]
        if (-not $prop) { throw "Missing ABI inventory for $abi ($label)." }
        $libs = @($prop.Value)
        $requiredLibs = @('libapp.so', 'libflutter.so', 'libsqlite3.so', 'libonnxruntime.so', 'libonnxruntime4j_jni.so')
        if ($abi -eq 'arm64-v8a') { $requiredLibs += 'libqdone_voice.so' }
        foreach ($required in $requiredLibs) {
            if ($libs -notcontains $required) { throw "Missing $required for $abi ($label)." }
        }
    }
    $zip = [System.IO.Compression.ZipFile]::OpenRead($file)
    try {
        $voiceAssets = @('en-ru-uk.tzf.qgz', 'silero_vad.onnx.qgz', 'manifest.json', 'NOTICE.txt', 'TinyASR-LICENSE.txt', 'Silero-VAD-LICENSE.txt')
        $allowedVoicePacks = @('en-ru-uk.tzf.qgz', 'silero_vad.onnx.qgz')
        $seenVoice = @{}
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -match '(?i)\.(onnx|qkeeper)$' -or $forbidden -contains $entry.Name) {
                throw "Forbidden model or key asset in ${label}: $($entry.FullName)"
            }
            if ($entry.FullName -match '(?i)\.qgz$' -and $allowedVoicePacks -notcontains $entry.Name) {
                throw "Unexpected compressed model asset in ${label}: $($entry.FullName)"
            }
            foreach ($name in $voiceAssets) {
                if ($entry.FullName -match "(^|/)voice_asr/$([regex]::Escape($name))$") { $seenVoice[$name] = $true }
            }
        }
        foreach ($name in $voiceAssets) {
            if (-not $seenVoice.ContainsKey($name)) { throw "Missing voice asset for ${label}: $name" }
        }
    } finally { $zip.Dispose() }
}
$zipalign = Get-ChildItem (Join-Path $sdk 'build-tools') -Filter 'zipalign.exe' -Recurse -File -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 1 -ExpandProperty FullName
if (-not $zipalign) { throw 'No zipalign.exe found.' }
foreach ($label in $abiSets.Keys) {
    $file = Join-Path $root "QDone-${Version}-${label}.apk"
    & $zipalign -c -v 4 $file | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "zipalign verification failed: $label." }
}
if ($referenceFingerprint -ne $expected) {
    throw "Signing certificate SHA-256 is $referenceFingerprint, expected $expected."
}
Write-Output "Verified two QDone $Version release APKs. Signing certificate SHA-256: $referenceFingerprint"
