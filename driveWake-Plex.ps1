<#
.SYNOPSIS
    Plex External Drive Wake-Up Monitor
.DESCRIPTION
    Monitors Plex Media Server debug logs in real time and wakes a sleeping
    external drive when media stored on that drive is browsed in the UI or
    present in Continue Watching on the Home screen.
.VERSION
    1.0.0
#>

$ScriptVersion = "v1.0"

# --- CONFIGURATION ---
$TargetDrive            = "E:"                                                   # Drive letter of your external HDD
$PlexToken              = "YOUR_PLEX_TOKEN_HERE"                                 # Paste your X-Plex-Token here
$LogPath                = "D:\Plex Media Server\Logs\Plex Media Server.log"      # Path to active Plex Media Server.log
$CooldownSec            = 300                                                    # Only wake once every 5 mins
$StatusLog              = "C:\Scripts\driveWake-Plex.log"                        # Script status & spin-up log
$MaxLogBytes            = 1MB                                                    # Rotate to .log.1 when it hits 1 MB
$WakeOnContinueWatching = $true                                                  # $true = wake on Home/Continue Watching, $false = disable
# ---------------------

$WakeFile = "$TargetDrive\.plex_wake"
$LastWake = [datetime]::MinValue

function Write-Log ($Msg) {
    if ((Test-Path $StatusLog) -and ((Get-Item $StatusLog).Length -ge $MaxLogBytes)) {
        $BackupLog = "$StatusLog.1"
        if (Test-Path $BackupLog) { Remove-Item $BackupLog -Force }
        Rename-Item -Path $StatusLog -NewName $BackupLog -Force
    }
    Add-Content -Path $StatusLog -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] $Msg"
}

function Invoke-DriveWake ($Reason) {
    $Now = Get-Date
    $Timer = [System.Diagnostics.Stopwatch]::StartNew()
    Set-Content -Path $WakeFile -Value $Now -Force
    $Timer.Stop()

    $SpinSec = [math]::Round($Timer.Elapsed.TotalSeconds, 2)
    $State   = if ($SpinSec -gt 1.5) { "SPUN UP FROM SLEEP" } else { "ALREADY AWAKE" }

    Write-Log "Triggered by $Reason | Wake time: ${SpinSec}s ($State)"
    return $Now
}

Write-Log "--- SCRIPT STARTED ($ScriptVersion | ContinueWatching: $WakeOnContinueWatching) ---"

if (-not (Test-Path $LogPath)) {
    Write-Log "ERROR: Cannot find Plex log at: $LogPath"
    exit
}

$LastPos = (Get-Item $LogPath).Length
Write-Log "Watching log: $LogPath"

try {
    while ($true) {
        Start-Sleep -Milliseconds 500
        
        if (-not (Test-Path $LogPath)) { continue }
        $FileInfo = Get-Item $LogPath

        if ($FileInfo.Length -lt $LastPos) {
            $LastPos = 0
        }

        if ($FileInfo.Length -gt $LastPos) {
            $Stream = [System.IO.File]::Open($LogPath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $Stream.Seek($LastPos, [System.IO.SeekOrigin]::Begin) | Out-Null
            $Reader = New-Object System.IO.StreamReader($Stream)
            $NewText = $Reader.ReadToEnd()
            $LastPos = $Stream.Position
            $Reader.Close()
            $Stream.Close()

            foreach ($Line in ($NewText -split "`r?`n")) {
                $Now = Get-Date
                if (($Now - $LastWake).TotalSeconds -le $CooldownSec) { continue }

                # 1. Standard Item/Show/Movie Browsing Trigger
                if ($Line -match "/library/metadata/(\d+)") {
                    $ItemID = $matches[1]
                    try {
                        $BaseUrl = "http://localhost:32400/library/metadata/" + $ItemID
                        $Xml = [xml](Invoke-WebRequest -Uri ($BaseUrl + "?X-Plex-Token=" + $PlexToken) -UseBasicParsing -TimeoutSec 2).Content
                        $Paths = $Xml.SelectNodes("//Part/@file") | ForEach-Object { $_.Value }

                        if (-not $Paths) {
                            $LeavesXml = [xml](Invoke-WebRequest -Uri ($BaseUrl + "/allLeaves?X-Plex-Token=" + $PlexToken) -UseBasicParsing -TimeoutSec 2).Content
                            $Paths = $LeavesXml.SelectNodes("//Part/@file") | ForEach-Object { $_.Value }
                        }

                        if ($Paths -match "^$TargetDrive") {
                            $TitleNode = $Xml.SelectSingleNode("//Video/@title | //Directory/@title")
                            $Title = if ($TitleNode) { $TitleNode.Value } else { "Item $ItemID" }
                            $LastWake = Invoke-DriveWake "'$Title'"
                        }
                    }
                    catch {
                        Write-Log "ERROR on Item $ItemID : $($_.Exception.Message)"
                    }
                }
                # 2. Optional Home Screen / Continue Watching Trigger
                elseif ($WakeOnContinueWatching -and ($Line -match "/hubs/continueWatching|/hubs/promoted")) {
                    try {
                        $HubUrl = "http://localhost:32400/hubs/continueWatching?X-Plex-Token=" + $PlexToken
                        $HubXml = [xml](Invoke-WebRequest -Uri $HubUrl -UseBasicParsing -TimeoutSec 2).Content
                        $HubPaths = $HubXml.SelectNodes("//Part/@file") | ForEach-Object { $_.Value }

                        if ($HubPaths -match "^$TargetDrive") {
                            $LastWake = Invoke-DriveWake "Home Screen (Continue Watching item on $TargetDrive)"
                        }
                    }
                    catch {
                        Write-Log "ERROR checking Continue Watching hub : $($_.Exception.Message)"
                    }
                }
            }
        }
    }
}
finally {
    Write-Log "--- SCRIPT STOPPED ($ScriptVersion) ---"
}
