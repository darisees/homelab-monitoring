<#
Pauses the homelab while a game is running, so the game gets its memory back.

A program counts as a game when it runs from one of the game folders. The containers are
stopped cleanly and WSL is shut down. Everything starts again once no game has been running
for ResumeAfterMinutes. If WSL was already off when the game started, nothing is changed.

  .\pause-for-games.ps1 -GameFolders 'D:\SteamLibrary\steamapps\common;D:\Games'
#>
param(
    [Parameter(Mandatory)] [string] $GameFolders,
    [string] $Distro = 'Ubuntu',
    [int] $CheckSeconds = 60,
    [double] $ResumeAfterMinutes = 5,
    # Helpers that live in game folders but are not games themselves.
    [string] $Ignore = 'wallpaper|anticheat|install|setup|redist|crash|unins|overlay|launcher|patcher|webhelper|cleanup|touchup|vconsole|^settings$|^steam'
)

$env:WSL_UTF8 = 1
$repo = Split-Path $PSScriptRoot -Parent
$folders = $GameFolders -split ';' | Where-Object { $_ } | ForEach-Object { $_.TrimEnd('\') + '\' }

function Get-GameNames {
    # Windows hides the path of some protected games, so their file names are used as a fallback.
    Get-ChildItem $folders -Recurse -Depth 6 -Filter *.exe -ErrorAction SilentlyContinue |
        Where-Object { $_.BaseName -notmatch $Ignore } | Select-Object -ExpandProperty Name -Unique
}

function Get-RunningGame {
    foreach ($p in Get-CimInstance Win32_Process -Property Name, ExecutablePath) {
        if (($p.Name -replace '\.exe$') -match $Ignore) { continue }
        if ($p.ExecutablePath) {
            foreach ($f in $folders) {
                if ($p.ExecutablePath.StartsWith($f, 'OrdinalIgnoreCase')) { return $p.Name -replace '\.exe$' }
            }
        }
        elseif ($script:gameNames -contains $p.Name) { return $p.Name -replace '\.exe$' }
    }
}

function Test-Homelab { (wsl.exe --list --running --quiet) -contains $Distro }

function Send-Discord([string] $title, [string] $text, [int] $color) {
    $line = Get-Content "$repo\.env" | Where-Object { $_ -match '^DISCORD_WEBHOOK_URL=.' } | Select-Object -Last 1
    if (-not $line) { return }
    $body = @{ embeds = @(@{ title = $title; description = $text; color = $color }) } | ConvertTo-Json -Depth 5
    try {
        Invoke-RestMethod ($line -replace '^DISCORD_WEBHOOK_URL=') -Method Post -ContentType 'application/json; charset=utf-8' `
            -Body ([Text.Encoding]::UTF8.GetBytes($body)) -TimeoutSec 10 | Out-Null
    }
    catch { Write-Output 'Discord message was not sent' }
}

$paused = $false
$lastGame = $null
$gameNames = Get-GameNames
$scanned = Get-Date

while ($true) {
    if ((Get-Date) - $scanned -gt [TimeSpan]::FromHours(6)) { $gameNames = Get-GameNames; $scanned = Get-Date }
    $game = Get-RunningGame

    if ($game) {
        $lastGame = Get-Date
        if (-not $paused -and (Test-Homelab)) {
            Write-Output "$(Get-Date -Format T) $game is running, pausing"
            # Stopped containers start again with Docker, because they use restart: always.
            wsl.exe -d $Distro --cd $repo -- docker compose stop 2>&1 | Out-Null
            wsl.exe --shutdown
            $paused = $true
            Send-Discord 'Homelab paused' "**$game** is running. Backups, alerts, and the daily summary are off until the game is closed." 0x95A5A6
        }
    }
    elseif ($paused -and (Get-Date) - $lastGame -gt [TimeSpan]::FromMinutes($ResumeAfterMinutes)) {
        Write-Output "$(Get-Date -Format T) no game is running, resuming"
        wsl.exe -d $Distro --exec /bin/true
        $paused = $false
        Send-Discord 'Homelab resumed' 'The game is closed. Containers are starting again.' 0x2DD4BF
    }
    Start-Sleep -Seconds $CheckSeconds
}
