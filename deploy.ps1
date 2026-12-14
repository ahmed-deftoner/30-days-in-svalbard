# Ghouls of Svalbard: export the Windows build and push it to itch.io.
#
#   .\deploy.ps1 -Version 0.1.1
#
# First time only: see DEPLOY.md (export templates, butler login, the two settings below).

param(
    [Parameter(Mandatory = $true)][string]$Version,
    [string]$Godot = "",                            # path to your Godot 4.8 .exe if it isn't found automatically
    [string]$Butler = "",                           # path to butler.exe if it isn't on PATH (found automatically otherwise)
    [string]$ItchTarget = "ahmed-deftoner/ghouls-of-svalbard:windows"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if ($ItchTarget -like "YOUR-ITCH-NAME*") {
    Write-Error "Edit `$ItchTarget at the top of deploy.ps1 (or pass -ItchTarget yourname/ghouls-of-svalbard:windows)."
}

# Find butler: -Butler, then PATH, then the itch app's copy, then common download folders.
function Find-Butler {
    if ($Butler -ne "" -and (Test-Path $Butler)) { return (Resolve-Path $Butler).Path }
    $cmd = Get-Command butler -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidates = @(
        "$env:APPDATA\itch\broth\butler\versions\*\butler.exe",
        "$env:USERPROFILE\Downloads\butler*\butler.exe",
        "$env:USERPROFILE\Downloads\butler.exe",
        "$env:USERPROFILE\butler\butler.exe",
        "C:\butler\butler.exe",
        "$env:LOCALAPPDATA\butler\butler.exe"
    )
    foreach ($c in $candidates) {
        $hit = Get-ChildItem $c -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    return $null
}
$ButlerExe = Find-Butler
if (-not $ButlerExe) {
    Write-Error "Can't find butler.exe. Pass -Butler 'C:\path\to\butler.exe' or add its folder to PATH (see DEPLOY.md)."
}
Write-Host "Using butler: $ButlerExe"

# Find Godot 4.8: -Godot, then PATH, then Downloads / Desktop / Program Files / Steam.
# Prefers the *_console.exe build so PowerShell waits for the export and shows its output.
function Find-Godot {
    if ($Godot -ne "" -and (Test-Path $Godot)) { $hit = (Resolve-Path $Godot).Path }
    else {
        $hit = $null
        foreach ($name in @("godot", "godot4")) {
            $cmd = Get-Command $name -ErrorAction SilentlyContinue
            if ($cmd) { $hit = $cmd.Source; break }
        }
        if (-not $hit) {
            $candidates = @(
                "$env:USERPROFILE\Downloads\Godot_v4.8*\Godot_v4.8*_win64*.exe",
                "$env:USERPROFILE\Downloads\Godot_v4.8*_win64*.exe",
                "$env:USERPROFILE\Desktop\Godot_v4.8*\Godot_v4.8*_win64*.exe",
                "$env:USERPROFILE\Desktop\Godot_v4.8*_win64*.exe",
                "$env:USERPROFILE\Godot*\Godot_v4.8*_win64*.exe",
                "C:\Godot*\Godot_v4.8*_win64*.exe",
                "$env:ProgramFiles\Godot*\Godot*.exe",
                "$env:LOCALAPPDATA\Programs\Godot*\Godot*.exe",
                "${env:ProgramFiles(x86)}\Steam\steamapps\common\Godot Engine\godot*.exe"
            )
            foreach ($c in $candidates) {
                $f = Get-ChildItem $c -File -ErrorAction SilentlyContinue | Sort-Object Name | Select-Object -First 1
                if ($f) { $hit = $f.FullName; break }
            }
        }
    }
    if (-not $hit) { return $null }
    if ($hit -notlike "*_console.exe") {
        $console = $hit -replace '\.exe$', '_console.exe'
        if (Test-Path $console) { $hit = $console }
    }
    return $hit
}
$GodotExe = Find-Godot
if (-not $GodotExe) {
    Write-Error "Can't find Godot 4.8. Pass -Godot 'C:\path\to\Godot_v4.8-stable_win64_console.exe'."
}
Write-Host "Using Godot: $GodotExe"

# Stamp the version into the game (shown on the title screen). UTF-8 without BOM.
$gs = Join-Path $PSScriptRoot "scripts/game_state.gd"
$text = [IO.File]::ReadAllText($gs) -replace 'const VERSION := ".*"', "const VERSION := `"$Version`""
[IO.File]::WriteAllText($gs, $text, (New-Object System.Text.UTF8Encoding $false))

$out = "build/windows"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory -Force $out | Out-Null

Write-Host "Exporting Windows build $Version ..."
& $GodotExe --headless --path . --export-release "Windows Desktop" "$out/GhoulsOfSvalbard.exe" | Out-Host
if (-not (Test-Path "$out/GhoulsOfSvalbard.exe")) { Write-Error "Export failed: no exe produced. Are the 4.8 export templates installed?" }

Write-Host "Pushing to itch.io ($ItchTarget) ..."
& $ButlerExe push $out $ItchTarget --userversion $Version
& $ButlerExe status $ItchTarget
Write-Host "Done. The itch app will offer testers the update."
