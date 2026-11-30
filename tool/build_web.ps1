# Builds both web sites:
#   build/web     student app   (lib/main.dart)        -> hosting target "app"
#   build/portal  admin portal  (lib/main_portal.dart) -> hosting target "portal"
# Then deploy with:  firebase deploy --only hosting:portal   (and/or hosting:app)
#
# Usage:  ./tool/build_web.ps1            # both
#         ./tool/build_web.ps1 -Only portal
param([ValidateSet('both', 'app', 'portal')] [string]$Only = 'both')

$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

if ($Only -in 'both', 'app') {
    flutter build web -t lib/main.dart
    if ($LASTEXITCODE -ne 0) { throw 'App build failed' }
}

if ($Only -in 'both', 'portal') {
    flutter build web -t lib/main_portal.dart --output build/portal
    if ($LASTEXITCODE -ne 0) { throw 'Portal build failed' }

    # web/index.html is shared, so give the portal its own tab title and
    # description (Flutter sets the title once it loads; this covers the
    # moment before that and link previews).
    $index = 'build/portal/index.html'
    $html = Get-Content $index -Raw
    $html = $html -replace '<title>.*?</title>', '<title>LGU Connect Portal</title>'
    $html = $html -replace '(<meta name="description" content=")[^"]*(")', '${1}LGU Connect admin and Venture Hub portal${2}'
    $html = $html -replace '(<meta name="apple-mobile-web-app-title" content=")[^"]*(")', '${1}LGU Portal${2}'
    Set-Content $index $html -NoNewline

    # Keep search engines out of the portal.
    Set-Content 'build/portal/robots.txt' "User-agent: *`nDisallow: /`n" -NoNewline
}
