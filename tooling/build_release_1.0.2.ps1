param(
    [string] $OutputDirectory = 'dist/qdone-1.0.2',
    [string] $ExpectedCertSha256 = $env:QDONE_RELEASE_CERT_SHA256
)
$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
if ((Get-Content 'android/app/build.gradle.kts' -Raw) -notmatch 'else\s*->\s*"com\.volkoweb\.qdone"') {
    throw 'This historical build script requires the old 1.0.2 checkout; use tooling/build_release.ps1 for QBiX production.'
}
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
    & flutter @args
    if ($LASTEXITCODE -ne 0) { throw "Flutter command failed with exit code $LASTEXITCODE." }
}
Run-Flutter pub get --enforce-lockfile
Run-Flutter analyze
Run-Flutter test
New-Item $OutputDirectory -ItemType Directory -Force | Out-Null
$gradleProperties = @(
    '--android-project-arg=qdoneKeeperLite=true',
    '--android-project-arg=qdoneProductionRelease=true'
)
$common = @('--release', '--build-name=1.0.2', '--build-number=65') + $gradleProperties
Run-Flutter build apk @common '--target-platform=android-arm,android-arm64,android-x64'
Copy-Item 'build/app/outputs/flutter-apk/app-release.apk' (Join-Path $OutputDirectory 'QDone-1.0.2-universal.apk') -Force
$split = @('--release', '--split-per-abi', '--build-name=1.0.2', '--build-number=65', '--target-platform=android-arm64') + $gradleProperties
Run-Flutter build apk @split
Copy-Item 'build/app/outputs/flutter-apk/app-arm64-v8a-release.apk' (Join-Path $OutputDirectory 'QDone-1.0.2-arm64-v8a.apk') -Force
& (Join-Path $PSScriptRoot '../docs/android-qa/verify-release-1.0.2.ps1') -Directory $OutputDirectory -ExpectedCertSha256 $ExpectedCertSha256
if ($LASTEXITCODE -ne 0) { throw 'Release APK verification failed.' }
Get-ChildItem (Join-Path $OutputDirectory 'QDone-1.0.2-*.apk') -File |
    Get-FileHash -Algorithm SHA256 |
    ForEach-Object { "$($_.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($_.Path))" } |
    Set-Content (Join-Path $OutputDirectory 'SHA256SUMS.txt') -Encoding ascii
Write-Output "APK output: $OutputDirectory"
