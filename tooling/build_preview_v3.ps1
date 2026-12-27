param([string] $OutputDirectory = 'dist/qdone-0.6-preview.13')

$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$sdk = $env:ANDROID_SDK_ROOT
if (-not $sdk) { $sdk = $env:ANDROID_HOME }
if (-not $sdk -or -not (Test-Path (Join-Path $sdk 'platforms/android-36/android.jar')) -or
    -not (Test-Path (Join-Path $sdk 'ndk/28.2.13676358/source.properties'))) {
    throw 'Set ANDROID_SDK_ROOT to Android SDK with platform 36 and NDK 28.2.13676358.'
}
$env:ANDROID_SDK_ROOT = $sdk
$env:ANDROID_HOME = $sdk
$env:ORG_GRADLE_PROJECT_qdonePreviewV3 = 'true'
$env:ORG_GRADLE_PROJECT_qdoneKeeperLite = 'true'
Remove-Item Env:ORG_GRADLE_PROJECT_qdonePreview -ErrorAction SilentlyContinue
function Run-Flutter {
    & flutter @args
    if ($LASTEXITCODE -ne 0) { throw "Flutter command failed with exit code $LASTEXITCODE." }
}
Run-Flutter pub get --enforce-lockfile
Run-Flutter analyze
Run-Flutter test
New-Item $OutputDirectory -ItemType Directory -Force | Out-Null
$options = @('--release', '--build-name=0.6.0-preview.13', '--build-number=2069',
             '--target-platform=android-arm,android-arm64,android-x64')
Run-Flutter build apk @options
Copy-Item 'build/app/outputs/flutter-apk/app-release.apk' (Join-Path $OutputDirectory 'QDone-0.6-Preview.13-universal.apk') -Force
Run-Flutter build apk --split-per-abi @options
foreach ($abi in @('armeabi-v7a', 'arm64-v8a', 'x86_64')) {
    Copy-Item "build/app/outputs/flutter-apk/app-$abi-release.apk" (Join-Path $OutputDirectory "QDone-0.6-Preview.13-$abi.apk") -Force
}
& (Join-Path $PSScriptRoot '../docs/android-qa/verify-release-set.ps1') -Directory $OutputDirectory
Get-ChildItem (Join-Path $OutputDirectory 'QDone-0.6-Preview.13-*.apk') -File |
    Get-FileHash -Algorithm SHA256 |
    ForEach-Object { "$($_.Hash.ToLowerInvariant())  $([IO.Path]::GetFileName($_.Path))" } |
    Set-Content (Join-Path $OutputDirectory 'SHA256SUMS.txt') -Encoding ascii
Write-Output "APK output: $OutputDirectory"
