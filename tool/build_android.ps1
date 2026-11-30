# Builds the two Android apps:
#   student -> Play Store bundle  build/app/outputs/bundle/studentRelease/app-student-release.aab
#   portal  -> installable APK     build/app/outputs/flutter-apk/app-portal-release.apk
#
# Usage:  ./tool/build_android.ps1                # both
#         ./tool/build_android.ps1 -Only portal
#
# Raise `version:` in pubspec.yaml before each Play Store upload.
# The portal needs portal_secrets.json (gitignored) holding
# PORTAL_APPCHECK_DEBUG_TOKEN, the App Check debug token that lets its AI
# features reach Gemini in lgu-one-ai.
param([ValidateSet('both', 'student', 'portal')] [string]$Only = 'both')

$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

# Gradle has packed a stale, already-stripped libapp.so into a flavor's
# APK after the Dart code changed. Clearing its native-lib outputs forces
# the fresh compile to be packaged.
function Clear-NativeLibCache([string]$variant) {
    foreach ($dir in 'merged_native_libs', 'stripped_native_libs', 'merged_jni_libs') {
        $path = "build/app/intermediates/$dir/$variant"
        if (Test-Path $path) { Remove-Item -Recurse -Force $path }
    }
}

if ($Only -in 'both', 'student') {
    Clear-NativeLibCache 'studentRelease'
    flutter build appbundle --release --flavor student -t lib/main.dart
    if ($LASTEXITCODE -ne 0) { throw 'Student bundle build failed' }
}

if ($Only -in 'both', 'portal') {
    if (-not (Test-Path 'portal_secrets.json')) {
        throw 'portal_secrets.json is missing, so AI features would not work in the portal.'
    }
    Clear-NativeLibCache 'portalRelease'
    flutter build apk --release --flavor portal -t lib/main_portal.dart --dart-define-from-file=portal_secrets.json
    if ($LASTEXITCODE -ne 0) { throw 'Portal APK build failed' }
}
