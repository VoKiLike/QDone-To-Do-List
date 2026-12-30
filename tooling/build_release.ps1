param(
    [string] $OutputDirectory = '',
    [string] $ExpectedCertSha256 = $env:QDONE_RELEASE_CERT_SHA256
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$versionLines = @(Get-Content 'pubspec.yaml' | Where-Object { $_ -match '^version:\s*[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+\s*$' })
if ($versionLines.Count -ne 1) { throw 'Set one stable version: MAJOR.MINOR.PATCH+CODE in pubspec.yaml.' }
$parsedVersion = [regex]::Match($versionLines[0], '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$')
if (-not $parsedVersion.Success) { throw 'Invalid stable version in pubspec.yaml.' }
$Version = $parsedVersion.Groups[1].Value
$BaseCode = [int]$parsedVersion.Groups[2].Value
if ($BaseCode -le 0 -or $BaseCode -ge (2100000000 - 2000)) { throw 'Invalid production versionCode.' }
if ([string]::IsNullOrWhiteSpace($OutputDirectory)) { $OutputDirectory = "dist/qdone-$Version" }
if ([string]::IsNullOrWhiteSpace($ExpectedCertSha256)) {
    $ExpectedCertSha256 = '48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631'
}
if ($ExpectedCertSha256.Replace(':', '').Trim() -notmatch '^[0-9a-fA-F]{64}$') { throw 'Invalid expected SHA-256 certificate.' }
foreach ($name in @('QDONE_RELEASE_KEYSTORE', 'QDONE_RELEASE_STORE_PASSWORD', 'QDONE_RELEASE_KEY_ALIAS', 'QDONE_RELEASE_KEY_PASSWORD')) {
    if ([string]::IsNullOrWhiteSpace([Environment]::GetEnvironmentVariable($name))) {
        throw "Set $name for the production release build."
    }
}
if (-not (Test-Path -LiteralPath $env:QDONE_RELEASE_KEYSTORE -PathType Leaf)) {
    throw 'QDONE_RELEASE_KEYSTORE must point to an existing local keystore.'
}
$sdk = $env:ANDROID_SDK_ROOT
if (-not $sdk) { $sdk = $env:ANDROID_HOME }
if (-not $sdk -or -not (Test-Path (Join-Path $sdk 'platforms/android-36/android.jar')) -or
    -not (Test-Path (Join-Path $sdk 'ndk/28.2.13676358/source.properties'))) {
    throw 'Set ANDROID_SDK_ROOT to Android SDK with platform 36 and NDK 28.2.13676358.'
}
$env:ANDROID_SDK_ROOT = $sdk
$env:ANDROID_HOME = $sdk
$env:ORG_GRADLE_PROJECT_qdoneKeeperLite = 'true'
$env:ORG_GRADLE_PROJECT_qdoneProductionRelease = 'true'
Remove-Item Env:ORG_GRADLE_PROJECT_qdonePreview -ErrorAction SilentlyContinue
Remove-Item Env:ORG_GRADLE_PROJECT_qdonePreviewV3 -ErrorAction SilentlyContinue
function Run-Flutter {
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & flutter @args
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }
    if ($exitCode -ne 0) { throw "Flutter command failed with exit code $exitCode." }
}
function Clear-FlutterNativeAssetCache {
    # Flutter 3.38 keeps an install_code_assets stamp in .dart_tool/flutter_build
    # while the Android native-asset .so files live under build/native_assets.
    # Switching build targets (Universal -> ARM64) can leave a stale stamp that
    # skips copying libsqlite3.so into the APK. Reset both caches per target.
    foreach ($path in @('.dart_tool/flutter_build', 'build/native_assets')) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
    }
}
Run-Flutter pub get --enforce-lockfile
Run-Flutter analyze
Run-Flutter test
New-Item $OutputDirectory -ItemType Directory -Force | Out-Null
$gradleProperties = @(
    '--android-project-arg=qdoneKeeperLite=true',
    '--android-project-arg=qdoneProductionRelease=true'
)
$common = @('--release', "--build-name=$Version", "--build-number=$BaseCode") + $gradleProperties
Clear-FlutterNativeAssetCache
Run-Flutter build apk @common '--target-platform=android-arm,android-arm64,android-x64'
Copy-Item 'build/app/outputs/flutter-apk/app-release.apk' (Join-Path $OutputDirectory "QDone-$Version-universal.apk") -Force
Clear-FlutterNativeAssetCache
$split = @('--release', '--split-per-abi', "--build-name=$Version", "--build-number=$BaseCode", '--target-platform=android-arm64') + $gradleProperties
Run-Flutter build apk @split
Copy-Item 'build/app/outputs/flutter-apk/app-arm64-v8a-release.apk' (Join-Path $OutputDirectory "QDone-$Version-arm64-v8a.apk") -Force
& (Join-Path $PSScriptRoot '../docs/android-qa/verify-release.ps1') -Directory $OutputDirectory -Version $Version -BaseCode $BaseCode -ExpectedCertSha256 $ExpectedCertSha256
if ($LASTEXITCODE -ne 0) { throw 'Release APK verification failed.' }
Get-ChildItem (Join-Path $OutputDirectory "QDone-$Version-*.apk") -File |
    Get-FileHash -Algorithm SHA256 |
    ForEach-Object { "$($_.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($_.Path))" } |
    Set-Content (Join-Path $OutputDirectory 'SHA256SUMS.txt') -Encoding ascii
Write-Output "APK output: $OutputDirectory"
