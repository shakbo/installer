<#
.SYNOPSIS
    Auto-install and configure Visual Studio Code with MSYS2/MinGW-w64 development environment.
#>
[CmdletBinding()]
param(
    [bool]$InstallVSCode = $true,
    [bool]$InstallMSYS2 = $true,
    [string]$MSYS2InstallPath = "C:\msys64",
    [bool]$InstallExtensions = $true,
    [bool]$DryRun = $false
)

# ==================== Global Variables ====================
$script:LogFile = Join-Path $env:TEMP "vscode-msys2-quick-setup-log.txt"
$script:VSCodeDownloadUrl = "https://update.code.visualstudio.com/latest/win32-x64/stable"
$script:MSYS2LatestReleaseUrl = "https://api.github.com/repos/msys2/msys2-installer/releases/latest"
$script:ErrorCount = 0

# ==================== Logging Functions ====================
function Write-Log {
    param(
        [string]$Message,
        [ValidateSet("INFO", "SUCCESS", "WARNING", "ERROR")]
        [string]$Level = "INFO"
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logMessage = "[$timestamp] [$Level] $Message"
    Add-Content -Path $script:LogFile -Value $logMessage -ErrorAction SilentlyContinue
    switch ($Level) {
        "SUCCESS" { Write-Host $Message -ForegroundColor Green }
        "WARNING" { Write-Host $Message -ForegroundColor Yellow }
        "ERROR"   { Write-Host $Message -ForegroundColor Red; $script:ErrorCount++ }
        default   { Write-Host $Message -ForegroundColor Cyan }
    }
}

function Write-Section {
    param([string]$Title)
    Write-Host "`n$('-' * 60)" -ForegroundColor Magenta
    Write-Host "  $Title" -ForegroundColor Magenta
    Write-Host "$('-' * 60)`n" -ForegroundColor Magenta
    Write-Log -Message "Starting: $Title"
}

# ==================== Permission Check and Elevation ====================
function Test-Administrator {
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($currentUser)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Invoke-ElevateScript {
    Write-Log -Message "Administrator privileges required, attempting elevation..." -Level "WARNING"
    $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    foreach ($param in $PSBoundParameters.GetEnumerator()) {
        $arguments += " -$($param.Key) `"$($param.Value)`""
    }
    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList $arguments -Wait
        exit
    }
    catch {
        Write-Log -Message "Failed to elevate privileges: $_" -Level "ERROR"
        exit 1
    }
}

# ==================== Download and Verification Functions ====================
function Get-FileWithProgress {
    param([string]$Url, [string]$OutputPath)
    Write-Log -Message "Downloading: $Url"
    if ($DryRun) { Write-Log -Message "[DRY RUN] Would download file." -Level "WARNING"; return $true }
    try {
        Invoke-WebRequest -Uri $Url -OutFile $OutputPath -UseBasicParsing
        Write-Log -Message "Download completed successfully." -Level "SUCCESS"
        return $true
    }
    catch {
        Write-Log -Message "Download failed: $_" -Level "ERROR"
        return $false
    }
}

function Get-LatestMSYS2DownloadUrl {
    Write-Log -Message "Fetching latest MSYS2 release information..."
    try {
        $response = Invoke-RestMethod -Uri $script:MSYS2LatestReleaseUrl -ErrorAction Stop
        $asset = $response.assets | Where-Object { $_.name -like "msys2-x86_64-*.exe" } | Select-Object -First 1
        if ($asset) {
            Write-Log -Message "Latest version: $($response.tag_name)" -Level "SUCCESS"
            return $asset.browser_download_url
        }
    }
    catch {
        Write-Log -Message "Failed to fetch latest release, using fallback URL." -Level "WARNING"
    }
    return "https://github.com/msys2/msys2-installer/releases/download/2024-01-28/msys2-x86_64-20240128.exe"
}

# ==================== VS Code Installation ====================
function Test-VSCodeInstalled {
    $vscodePaths = @(
        (Join-Path $env:ProgramFiles "Microsoft VS Code\Code.exe"),
        (Join-Path $env:LOCALAPPDATA "Programs\Microsoft VS Code\Code.exe")
    )
    foreach ($path in $vscodePaths) {
        if (Test-Path -Path $path -PathType Leaf) {
            Write-Log -Message "Found existing VS Code installation: $path" -Level "INFO"
            return $true
        }
    }
    return $false
}

function Install-VSCode {
    Write-Section "Installing Visual Studio Code"
    if (Test-VSCodeInstalled) {
        Write-Log -Message "VS Code is already installed, skipping installation." -Level "WARNING"
        return $true
    }
    $installerPath = Join-Path $env:TEMP "VSCodeSetup.exe"
    if (-not (Get-FileWithProgress -Url $script:VSCodeDownloadUrl -OutputPath $installerPath)) { return $false }
    if ($DryRun) { Write-Log -Message "[DRY RUN] Would install VS Code." -Level "WARNING"; return $true }
    
    Write-Log -Message "Starting VS Code silent installation..."
    $installArgs = "/VERYSILENT /NORESTART /MERGETASKS=!runcode,addcontextmenufiles,addcontextmenufolders,associatewithfiles,addtopath"
    
    $process = Start-Process -FilePath $installerPath -ArgumentList $installArgs -Wait -PassThru
    if ($process.ExitCode -eq 0) {
        Write-Log -Message "VS Code installation successful." -Level "SUCCESS"
        return $true
    }
    Write-Log -Message "VS Code installation failed (Exit Code: $($process.ExitCode))." -Level "ERROR"
    return $false
}

# ==================== MSYS2 Installation ====================
function Install-MSYS2 {
    Write-Section "Installing MSYS2"
    if (Test-Path "$MSYS2InstallPath\msys2.exe") {
        Write-Log -Message "MSYS2 is already installed at $MSYS2InstallPath." -Level "WARNING"
        return $true
    }
    $downloadUrl = Get-LatestMSYS2DownloadUrl
    $installerPath = Join-Path $env:TEMP "msys2-installer.exe"
    if (-not (Get-FileWithProgress -Url $downloadUrl -OutputPath $installerPath)) { return $false }
    if ($DryRun) { Write-Log -Message "[DRY RUN] Would install MSYS2." -Level "WARNING"; return $true }
    Write-Log -Message "Starting MSYS2 silent installation to $MSYS2InstallPath..."
    $installArgs = "install --root `"$MSYS2InstallPath`" --confirm-command"
    $process = Start-Process -FilePath $installerPath -ArgumentList $installArgs -Wait -PassThru
    if ($process.ExitCode -eq 0) {
        Write-Log -Message "MSYS2 installation successful." -Level "SUCCESS"
        return $true
    }
    Write-Log -Message "MSYS2 installation failed (Exit Code: $($process.ExitCode))." -Level "ERROR"
    return $false
}

function Install-MinGWToolchain {
    Write-Section "Installing MinGW-w64 Toolchain"
    $bashPath = "$MSYS2InstallPath\usr\bin\bash.exe"
    if (-not (Test-Path $bashPath)) {
        Write-Log -Message "MSYS2 bash not found. Cannot install toolchain." -Level "ERROR"
        return $false
    }
    if ($DryRun) { Write-Log -Message "[DRY RUN] Would install MinGW toolchain." -Level "WARNING"; return $true }
    Write-Log -Message "Updating package database and installing toolchain... (This may take several minutes)" -Level "INFO"
    $installCmd = "pacman -Syu --noconfirm && pacman -S --needed --noconfirm base-devel mingw-w64-ucrt-x86_64-toolchain"
    
    # UPDATED: Added -NoNewWindow to run the process in the current console.
    $process = Start-Process -FilePath $bashPath -ArgumentList "-lc", "`"$installCmd`"" -Wait -PassThru -NoNewWindow
    
    if ($process.ExitCode -eq 0) {
        Write-Log -Message "MinGW toolchain installed successfully." -Level "SUCCESS"
        return $true
    }
    Write-Log -Message "MinGW toolchain installation failed. Please run manually if needed." -Level "ERROR"
    return $false
}

# ==================== PATH and Extensions ====================
function Add-ToPath {
    param([string]$PathToAdd)
    $scope = "Machine"
    $currentPath = [Environment]::GetEnvironmentVariable("Path", $scope)
    if ($currentPath -like "*$PathToAdd*") { return }
    if ($DryRun) { Write-Log -Message "[DRY RUN] Would add '$PathToAdd' to system PATH." -Level "WARNING"; return }
    $newPath = $currentPath + ";" + $PathToAdd
    [Environment]::SetEnvironmentVariable("Path", $newPath, $scope)
    Write-Log -Message "Added '$PathToAdd' to system PATH. A terminal restart is required." -Level "SUCCESS"
}

function Get-VSCodePath {
    $vscodePaths = @(
        (Join-Path $env:ProgramFiles "Microsoft VS Code\bin\code.cmd"),
        (Join-Path $env:LOCALAPPDATA "Programs\Microsoft VS Code\bin\code.cmd")
    )
    foreach ($path in $vscodePaths) {
        if (Test-Path -Path $path -PathType Leaf) {
            return $path
        }
    }
    $codeInPath = Get-Command code -ErrorAction SilentlyContinue
    if ($codeInPath) {
        return $codeInPath.Source
    }
    return $null
}

function Install-VSCodeExtensions {
    Write-Section "Installing VS Code Extensions"
    if ($DryRun) { Write-Log -Message "[DRY RUN] Would install extensions." -Level "WARNING"; return }

    $codePath = Get-VSCodePath
    if (-not $codePath) {
        Write-Log -Message "Cannot find VS Code executable, skipping extension installation." -Level "ERROR"
        return
    }
    Write-Log -Message "Using VS Code executable at: $codePath"

    $extensions = @("ms-vscode.cpptools", "formulahendry.code-runner")
    foreach ($ext in $extensions) {
        Write-Log -Message "Installing extension: $ext"
        try {
            & $codePath --install-extension $ext --force
        }
        catch {
             Write-Log -Message "Failed to install extension $ext. Error: $_" -Level "WARNING"
        }
    }
}

# ==================== Main Execution Flow ====================
function Start-Setup {
    Write-Host "`n--- MSYS2/MinGW-w64 + Visual Studio Code Setup ---" -ForegroundColor Cyan
    Write-Log -Message "Script execution started"
    if ($DryRun) { Write-Host "`nDRY RUN MODE: Operations will be shown but not executed.`n" -ForegroundColor Yellow }
    
    if (-not (Test-Administrator)) {
        Invoke-ElevateScript
    } else {
        Write-Log -Message "Running with administrator privileges." -Level "SUCCESS"
    }

    if ($InstallVSCode) {
        if (-not (Install-VSCode)) {
            Write-Log -Message "VS Code installation failed, but continuing..." -Level "WARNING"
        }
    }

    if ($InstallMSYS2) {
        if (Install-MSYS2) {
            Install-MinGWToolchain
        } else {
            Write-Log -Message "MSYS2 installation failed. Cannot continue." -Level "ERROR"
            return
        }
    }

    $mingwBinPath = "$MSYS2InstallPath\ucrt64\bin"
    if (Test-Path $mingwBinPath) { Add-ToPath -PathToAdd $mingwBinPath }

    if ($InstallExtensions) {
        Install-VSCodeExtensions
    }

    Write-Section "Installation Complete"
    if ($script:ErrorCount -eq 0) {
        Write-Host "All steps completed successfully!" -ForegroundColor Green
    } else {
        Write-Host "Completed with $script:ErrorCount errors/warnings. Please check the log." -ForegroundColor Yellow
    }
    
    $finalMessage = @"

--- Next Steps ---

1. IMPORTANT: Restart your terminal or PC to apply PATH changes.
2. Open a NEW terminal and run 'gcc --version' to verify the installation.
3. Open a project folder in VS Code and start coding!

--- Troubleshooting ---

- If 'gcc' is not recognized: Make sure '$mingwBinPath' is in your system PATH.
- For a detailed log, see: $script:LogFile

"@
    Write-Host $finalMessage -ForegroundColor Cyan
    Write-Log -Message "Script execution finished."
}

# ==================== Execute Script ====================
try {
    Start-Setup
}
catch {
    Write-Log -Message "A critical error occurred: $_" -Level "ERROR"
    exit 1
}