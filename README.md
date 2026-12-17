# Plex External Drive Wake-Up (`driveWake-Plex.ps1`) — v1.0

![Version](https://shields.io)
![Platform](https://shields.io)
![PowerShell](https://shields.io)

A lightweight, silent PowerShell background monitor for **Windows Plex Media Servers** that prevents playback timeouts on smart TV clients (such as LG webOS) when media is stored on large external USB hard drives that spin down during idle periods.

---

## Why This Exists

Smart TV Plex apps (especially LG webOS) enforce a hardcoded **~10–15 second playback timeout**. When a large external USB drive goes to sleep, spinning the platters back up often takes 7–12 seconds—causing the TV client to throw a playback error on the first attempt.

Rather than disabling drive sleep altogether or keeping every drive spinning 24/7, `driveWake-Plex.ps1` tails your live `Plex Media Server.log` in real time. The moment you browse to a movie, TV show, or season stored on your external drive (or optionally open the Home screen while a drive item sits in **Continue Watching**), the script touches a hidden `.plex_wake` file—giving the drive plenty of time to spin up while you are still reading the synopsis or picking an episode.

---

## Features

* **Selective Drive Waking:** Queries Plex's local XML API (`/library/metadata/<id>` and `/allLeaves`) to verify the media's actual file path. Browsing content stored on other drives or network shares (e.g., FreeNAS/TrueNAS) leaves your external USB drive asleep.
* **Optional Home Screen Trigger:** Can optionally inspect `/hubs/continueWatching` when a client loads the Home screen and wake the drive if an in-progress item resides on it.
* **Spin-Up Performance Logging:** Measures and logs the exact disk write latency on every wake event so you can see whether the drive spun up from sleep (`> 1.5s`) or was already awake (`< 0.2s`).
* **Non-Locking Log Reader & Rotation Handling:** Uses `FileShare.ReadWrite` byte-offset streaming so it never locks Plex's log file and seamlessly handles Plex's automatic log rotation.
* **Self-Maintaining Log File:** Automatically rotates `driveWake-Plex.log` to `driveWake-Plex.log.1` at `1 MB` (capping total disk usage at `2 MB`).

---

## Prerequisites

1. **Windows 10 / 11** running **Plex Media Server**.
2. **Plex Debug Logging Enabled:**
   * Open Plex Web (`http://localhost:32400/web`) → **Settings** → **General** → **Show Advanced**.
   * Ensure **Enable Plex Media Server debug logging** is checked *(leave Verbose logging unchecked)*.
3. **Your `X-Plex-Token`:**
   * Open any media item in Plex Web → click **`...`** → **Get Info** → **View XML**.
   * Copy the token string at the end of the URL after `X-Plex-Token=`.

---

## Installation & Configuration

### 1. Save the Script
Create a directory (e.g., `C:\Scripts\`) and place `driveWake-Plex.ps1` inside it.

### 2. Edit Configuration Variables
Open `driveWake-Plex.ps1` and update the configuration block at the top of the file:

```powershell
# --- CONFIGURATION ---
$TargetDrive            = "E:"                                                   # Drive letter of your external HDD
$PlexToken              = "YOUR_PLEX_TOKEN_HERE"                                 # Paste your X-Plex-Token here
$LogPath                = "D:\Plex Media Server\Logs\Plex Media Server.log"      # Path to active Plex Media Server.log
$CooldownSec            = 300                                                    # Only wake once every 5 mins
$StatusLog              = "C:\Scripts\driveWake-Plex.log"                        # Script status & spin-up log
$MaxLogBytes            = 1MB                                                    # Rotate to .log.1 when it hits 1 MB
$WakeOnContinueWatching = $true                                                  # $true = wake on Home/Continue Watching, $false = disable
# ---------------------
```

| Variable | Description |
| :--- | :--- |
| `$TargetDrive` | Drive letter (with colon) of the external drive you want to wake (e.g., `"E:"`). |
| `$PlexToken` | Your local Plex authentication token. |
| `$LogPath` | Full path to your active `Plex Media Server.log`. *(Check **Settings → General → Show Advanced → The path where local application data is stored** if you moved Plex's data directory off `C:`.)* |
| `$CooldownSec` | Minimum seconds between wake triggers to avoid unnecessary disk activity while browsing. |
| `$StatusLog` | Output path for the script's own status and spin-up duration log. |
| `$MaxLogBytes` | Maximum log size before rotating to `.log.1` (default: `1MB`). |
| `$WakeOnContinueWatching` | Set to `$true` to wake the drive when opening the Plex Home screen if a **Continue Watching** item is on `$TargetDrive`; set to `$false` to only wake when opening a specific show/movie page. |

---

## Running Silently at Startup (Task Scheduler)

To run the script invisibly in the background with no open PowerShell window:

1. Open **Task Scheduler** and click **Create Task** *(do not use Create Basic Task)*.
2. **General Tab:**
   * **Name:** `Plex Drive Wake`
   * Select **Run whether user is logged on or not** *(prevents any console window from appearing)*.
   * Check **Hidden**.
3. **Triggers Tab:**
   * Click **New** → Begin the task: **At startup** → Click **OK**.
4. **Actions Tab:**
   * Click **New** → Action: **Start a program**
   * **Program/script:** `powershell.exe`
   * **Add arguments:**
     ```text
     -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\Scripts\driveWake-Plex.ps1"
     ```
5. **Settings Tab:**
   * **Uncheck** `Stop the task if it runs longer than: 3 days` *(so Windows never terminates the monitoring loop)*.
   * Check `If the running task does not end when requested, force it to stop`.
6. Click **OK**, enter your Windows password when prompted, then right-click the task and select **Run**.

---

## Monitoring & Example Log Output

Open `C:\Scripts\driveWake-Plex.log` to verify the script is running and see how long your drive takes to wake:

```text
[2026-12-17 19:45:01] --- SCRIPT STARTED (v1.0 | ContinueWatching: True) ---
[2026-12-17 19:45:01] Watching log: D:\Plex Media Server\Logs\Plex Media Server.log
[2026-12-17 20:12:14] Triggered by 'Severance' | Wake time: 8.42s (SPUN UP FROM SLEEP)
[2026-12-17 20:48:33] Triggered by 'Dune: Part Two' | Wake time: 0.03s (ALREADY AWAKE)
```

* **`SPUN UP FROM SLEEP` (> 1.5s):** The drive was asleep and spun up in the background before playback started.
* **`ALREADY AWAKE` (< 1.5s):** The drive platters were already spinning when the trigger fired.

---

## Troubleshooting

* **Nothing logs when browsing shows:**
  * Verify **Enable Plex Media Server debug logging** is enabled in Plex Settings.
  * Confirm `$LogPath` points to your *active* log file (check its **Date modified** timestamp in File Explorer to ensure Plex is actively writing to it).
* **Editing the script:**
  * Always **End** the task in Task Scheduler before saving edits to `driveWake-Plex.ps1`, then click **Run** again to reload the updated script.

---

## Changelog

### v1.0 (2026-12-17)
* Initial release (`driveWake-Plex.ps1`).
* Real-time, non-locking Plex log tailing with automatic log rotation handling.
* Item, show, season (`/allLeaves`), and optional Home screen (`/hubs/continueWatching`) drive wake triggers.
* Built-in spin-up latency benchmarking and `1 MB` `.log.1` status log rotation.
