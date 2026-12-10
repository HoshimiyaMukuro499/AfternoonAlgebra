# Run the AfternoonAlgebra RL trainer (ASCII fallback + UTF-8 BOM for PS 5.1).
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$Rest
)
$ErrorActionPreference = 'Stop'
$project = Resolve-Path (Join-Path $PSScriptRoot '..\..')

if (-not $Rest -or $Rest.Count -eq 0) {
    $Rest = @('--games', '1000', '--out', 'res://ai/rl/runs/auto')
}

$godot = $env:GODOT_BIN
if (-not $godot) {
    $cmd = Get-Command godot -ErrorAction SilentlyContinue
    if ($cmd) { $godot = $cmd.Source }
}
if (-not $godot) {
    $cmd = Get-Command godot4 -ErrorAction SilentlyContinue
    if ($cmd) { $godot = $cmd.Source }
}
if (-not $godot) {
    $candidates = @(
        (Join-Path $env:USERPROFILE 'Desktop\项目与代码\Godot\Godot_v4.6.2-stable_win64_console.exe'),
        (Join-Path $env:USERPROFILE 'Desktop\项目与代码\Godot\Godot_v4.6.2-stable_win64.exe'),
        'C:\Program Files\Godot\Godot_v4.6.2-stable_win64_console.exe'
    )
    foreach ($c in $candidates) {
        if (Test-Path $c) { $godot = $c; break }
    }
}
if (-not $godot) {
    Write-Error 'Godot not found. Set $env:GODOT_BIN to Godot_v4.6.2-stable_win64_console.exe'
    exit 1
}

Write-Host "[RL] Godot: $godot"
Write-Host "[RL] Project: $project"
Push-Location $project
try {
    & $godot --headless -s res://ai/rl/train_headless.gd -- @Rest
} finally {
    Pop-Location
}
