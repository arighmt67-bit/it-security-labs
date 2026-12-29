<#
.SYNOPSIS
    IT Provisioning Script - LabFleet (Windows 11)
.DESCRIPTION
    All-in-one script untuk setup laptop karyawan baru:
    1. Buat local user account
    2. Install Wazuh agent
    Manager dan registration password dibaca dari env WAZUH_MANAGER dan WAZUH_REGISTRATION_PASSWORD.
.EXAMPLE
    .\provision-laptop.ps1
#>

param (
    [string]$Username,
    [string]$FullName,
    [switch]$MakeAdmin,
    [switch]$SkipWazuh,
    [switch]$SkipUser,
    [switch]$SkipSysmon,
    [switch]$SkipUSBLock,
    [switch]$SkipScreenLock,
    [switch]$SkipMalwareBlock,
    [switch]$SkipApps,
    [switch]$LibreOnly,
    [switch]$AnyDeskOnly,
    [switch]$TelegramOnly,
    [switch]$TrioOnly,
    [switch]$UnlockUSB,
    [switch]$UnblockMalware
)

# ============================================================
# CONFIGURATION
# ============================================================
$WazuhVersion   = "4.14.4"
$MsiUrl         = "https://packages.wazuh.com/4.x/windows/wazuh-agent-$WazuhVersion-1.msi"
$WazuhManager   = $env:WAZUH_MANAGER
$WazuhPassword  = $env:WAZUH_REGISTRATION_PASSWORD
if (-not $SkipWazuh -and (-not $WazuhManager -or -not $WazuhPassword)) {
    Write-Error "Set env WAZUH_MANAGER dan WAZUH_REGISTRATION_PASSWORD dulu (atau pakai -SkipWazuh)."
    exit 1
}
$WazuhInstallDir = "$env:ProgramFiles (x86)\ossec-agent"
$MsiPath        = "$env:TEMP\wazuh-agent.msi"

# Sysmon + Active Response (official sources)
$SysmonZipUrl     = "https://download.sysinternals.com/files/Sysmon.zip"
$SysmonConfigUrl  = "https://raw.githubusercontent.com/SwiftOnSecurity/sysmon-config/master/sysmonconfig-export.xml"
$RespondZipUrl    = $env:AR_ZIP_URL   # URL to your own auto_respond.zip
$SysmonDir        = "$env:TEMP\sysmon-install"
$ARDir            = "$WazuhInstallDir\active-response\bin"

# Malware Domain Blocklist (ISO 27001 A.8.7 - Protection against malware)
# Feed murni malware/C2 dari abuse.ch (URLhaus + ThreatFox), sinkhole ke 0.0.0.0.
$MalwareFeeds = @(
    "https://urlhaus.abuse.ch/downloads/hostfile/",
    "https://threatfox.abuse.ch/downloads/hostfile/"
)
$HostsPath        = "$env:SystemRoot\System32\drivers\etc\hosts"
$MalwareMarkerBeg = "# === LAB MALWARE BLOCKLIST BEGIN (ISO 27001 A.8.7) ==="
$MalwareMarkerEnd = "# === LAB MALWARE BLOCKLIST END ==="
$MalwareCacheDir  = "$env:ProgramData\LabFleet-Provisioning"
$MalwareRefreshPS = "$MalwareCacheDir\refresh-malware-blocklist.ps1"
$MalwareTaskName  = "LabFleet-MalwareBlocklistRefresh"

$Groups = @(
    "default", "Finance", "HR", "Engineering", "Sales", "IT"
)

# ============================================================
# APPLICATION SETS (via winget)
# ============================================================
# Full provisioning (menu 1) -> semua apps standar karyawan.
# Menu 4 (Essential apps) -> subset ringan tanpa security hardening.
$AppsFull = @(
    @{ Name = "Google Chrome";  Id = "Google.Chrome" },
    @{ Name = "AnyDesk";        Id = "AnyDesk.AnyDesk" },
    @{ Name = "Zoom";           Id = "Zoom.Zoom" }
)
$AppsEssential = @(
    @{ Name = "Telegram";       Id = "Telegram.TelegramDesktop" },
    @{ Name = "LibreOffice";    Id = "TheDocumentFoundation.LibreOffice" },
    @{ Name = "WhatsApp";       Id = "WhatsApp.WhatsApp" }
)
$AppLibreOnly = @(
    @{ Name = "LibreOffice";    Id = "TheDocumentFoundation.LibreOffice" }
)
$AppAnyDeskOnly = @(
    @{ Name = "AnyDesk";        Id = "AnyDesk.AnyDesk" }
)
$AppTelegramOnly = @(
    @{ Name = "Telegram";       Id = "Telegram.TelegramDesktop" }
)
$AppsTrio = @(
    @{ Name = "LibreOffice";    Id = "TheDocumentFoundation.LibreOffice" },
    @{ Name = "AnyDesk";        Id = "AnyDesk.AnyDesk" },
    @{ Name = "Telegram";       Id = "Telegram.TelegramDesktop" }
)

# ============================================================
# HELPER
# ============================================================
function Write-Color($Text, $Color) {
    Write-Host $Text -ForegroundColor $Color
}

function Show-Banner {
    Write-Host ""
    Write-Color "============================================" "Cyan"
    Write-Color "  IT Provisioning - LabFleet (Windows 11)" "Cyan"
    Write-Color "============================================" "Cyan"
    Write-Host ""
}

# ============================================================
# HELPER: INSTALL APPS via winget (reusable)
# ============================================================
# Dipakai oleh Full Provisioning (menu 1) & Essential Apps (menu 4).
# Return $true kalau SEMUA app sukses/terpasang, $false kalau ada yang gagal.
function Install-AppSet {
    param(
        [array]$Apps,
        [string]$Title = "INSTALL APPLICATIONS"
    )

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  $Title" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""

    # --- Pastikan winget tersedia ---
    $winget = Get-Command winget -ErrorAction SilentlyContinue
    if (-not $winget) {
        Write-Color "[ERROR] winget (App Installer) tidak ditemukan!" "Red"
        Write-Color "        Install 'App Installer' dari Microsoft Store, lalu ulangi." "Yellow"
        Write-Color "        Store: https://apps.microsoft.com/detail/9nblggh4nns1" "DarkGray"
        return $false
    }

    $allOk = $true
    foreach ($app in $Apps) {
        $name = $app.Name
        $id   = $app.Id
        Write-Color "[APP] Installing $name ($id)..." "Yellow"

        # Idempotent: skip kalau sudah terpasang
        $installed = winget list --id $id --exact --accept-source-agreements 2>$null | Select-String -SimpleMatch $id
        if ($installed) {
            Write-Color "  [SKIP] $name sudah terpasang." "DarkGray"
            continue
        }

        try {
            $p = Start-Process -FilePath "winget" -ArgumentList @(
                "install", "--id", $id, "--exact", "--silent",
                "--accept-package-agreements", "--accept-source-agreements",
                "--scope", "machine"
            ) -Wait -PassThru -NoNewWindow

            # winget exit codes: 0 = ok; -1978335189 = sudah terpasang/no upgrade
            if ($p.ExitCode -eq 0 -or $p.ExitCode -eq -1978335189) {
                Write-Color "  [OK] $name terpasang." "Green"
            } else {
                # Retry tanpa --scope machine (sebagian app cuma support user-scope)
                Write-Color "  [WARN] exit $($p.ExitCode), retry tanpa scope machine..." "DarkGray"
                $p2 = Start-Process -FilePath "winget" -ArgumentList @(
                    "install", "--id", $id, "--exact", "--silent",
                    "--accept-package-agreements", "--accept-source-agreements"
                ) -Wait -PassThru -NoNewWindow
                if ($p2.ExitCode -eq 0 -or $p2.ExitCode -eq -1978335189) {
                    Write-Color "  [OK] $name terpasang." "Green"
                } else {
                    Write-Color "  [ERROR] $name gagal (exit: $($p2.ExitCode))" "Red"
                    $allOk = $false
                }
            }
        } catch {
            Write-Color "  [ERROR] $name gagal: $($_.Exception.Message)" "Red"
            $allOk = $false
        }
    }

    Write-Host ""
    if ($allOk) {
        Write-Color "[DONE] Semua aplikasi selesai diproses." "Green"
    } else {
        Write-Color "[WARN] Sebagian aplikasi gagal - cek log di atas." "Yellow"
    }
    return $allOk
}

# ============================================================
# CHECK ADMIN
# ============================================================
Show-Banner

$isAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Color "[ERROR] Script harus dijalankan sebagai Administrator!" "Red"
    Write-Host ""
    Write-Color "Cara:" "Yellow"
    Write-Color "  Right-click Start -> Terminal (Admin)" "Yellow"
    Write-Color "  atau Right-click PowerShell -> Run as Administrator" "Yellow"
    Write-Host ""
    Read-Host "Tekan Enter untuk keluar"
    exit 1
}
Write-Color "[OK] Running as Administrator" "Green"

# ============================================================
# ROLLBACK MODE: UNLOCK USB (-UnlockUSB)
# ============================================================
# Mengembalikan akses USB storage. USBSTOR Start=3 (Manual/default),
# hapus policy RemovableStorageDevices. Untuk kebutuhan sah:
# transfer data resmi, troubleshooting, decommission device.
if ($UnlockUSB) {
    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  ROLLBACK: UNLOCK USB STORAGE" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""
    try {
        Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR" `
            -Name "Start" -Value 3 -Type DWord -ErrorAction Stop
        Write-Color "[OK] USBSTOR driver re-enabled (Start=3)" "Green"

        $uaspStor = "HKLM:\SYSTEM\CurrentControlSet\Services\UASPStor"
        if (Test-Path $uaspStor) {
            Set-ItemProperty -Path $uaspStor -Name "Start" -Value 3 -Type DWord -ErrorAction SilentlyContinue
            Write-Color "[OK] UASPStor re-enabled" "Green"
        }

        $rsdBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices"
        if (Test-Path $rsdBase) {
            Remove-Item -Path $rsdBase -Recurse -Force -ErrorAction SilentlyContinue
            Write-Color "[OK] Group Policy removable storage dihapus" "Green"
        }

        Write-Host ""
        Write-Color "[DONE] USB storage sudah di-unlock. Restart PC agar efektif." "Green"
    } catch {
        Write-Color "[ERROR] Unlock gagal: $($_.Exception.Message)" "Red"
    }
    Write-Host ""
    Read-Host "Tekan Enter untuk keluar"
    exit 0
}

# ============================================================
# ROLLBACK MODE: UNBLOCK MALWARE DOMAINS (-UnblockMalware)
# ============================================================
# Menghapus blok malware domain dari hosts file + scheduled task.
# Untuk troubleshooting false-positive atau decommission.
if ($UnblockMalware) {
    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  ROLLBACK: UNBLOCK MALWARE DOMAINS" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""
    try {
        if (Test-Path $HostsPath) {
            $content = Get-Content $HostsPath -ErrorAction Stop
            $out = New-Object System.Collections.Generic.List[string]
            $inBlock = $false
            foreach ($line in $content) {
                if ($line -eq $MalwareMarkerBeg) { $inBlock = $true; continue }
                if ($line -eq $MalwareMarkerEnd) { $inBlock = $false; continue }
                if (-not $inBlock) { $out.Add($line) }
            }
            Set-Content -Path $HostsPath -Value $out -Encoding ASCII -ErrorAction Stop
            Write-Color "[OK] Blok malware dihapus dari hosts file" "Green"
        }
        $task = Get-ScheduledTask -TaskName $MalwareTaskName -ErrorAction SilentlyContinue
        if ($task) {
            Unregister-ScheduledTask -TaskName $MalwareTaskName -Confirm:$false -ErrorAction SilentlyContinue
            Write-Color "[OK] Scheduled task refresh dihapus" "Green"
        }
        ipconfig /flushdns | Out-Null
        Write-Color "[OK] DNS cache di-flush" "Green"
        Write-Host ""
        Write-Color "[DONE] Malware blocklist sudah di-unblock." "Green"
    } catch {
        Write-Color "[ERROR] Unblock gagal: $($_.Exception.Message)" "Red"
    }
    Write-Host ""
    Read-Host "Tekan Enter untuk keluar"
    exit 0
}

# ============================================================
# MAIN MENU
# ============================================================
Write-Host ""
Write-Color "Pilih mode:" "Yellow"
Write-Host ""
Write-Color "  [1] Full Provisioning (User + Apps + Wazuh + Sysmon + USB Lock + Screen Lock)" "White"
Write-Color "      Buat local user + install apps (Chrome, AnyDesk, Zoom) + Wazuh + Sysmon + Active Response + USB lockdown + screen auto-lock + malware block" "DarkGray"
Write-Host ""
Write-Color "  [2] Buat Local User saja" "White"
Write-Color "      Skip Apps/Wazuh/Sysmon/USB/Screen/Malware" "DarkGray"
Write-Host ""
Write-Color "  [3] Install Wazuh + Sysmon saja" "White"
Write-Color "      Skip user creation, apps, USB lockdown, screen lock & malware block" "DarkGray"
Write-Host ""
Write-Color "  [4] Install Essential Apps (Telegram, LibreOffice, WhatsApp)" "White"
Write-Color "      Install paket aplikasi komunikasi & produktivitas standar" "DarkGray"
Write-Host ""
Write-Color "  [5] Install LibreOffice saja" "White"
Write-Color "      Download & pasang LibreOffice suite (Writer, Calc, Impress)" "DarkGray"
Write-Host ""
Write-Color "  [6] Install AnyDesk saja" "White"
Write-Color "      Download & pasang remote support client AnyDesk" "DarkGray"
Write-Host ""
Write-Color "  [7] Install Telegram saja" "White"
Write-Color "      Download & pasang Telegram Desktop" "DarkGray"
Write-Host ""
Write-Color "  [8] Install Paket Pilihan (LibreOffice + AnyDesk + Telegram)" "White"
Write-Color "      Download & pasang 3 aplikasi ini sekaligus tanpa komponen lain" "DarkGray"
Write-Host ""
$menuChoice = Read-Host "Pilih (1/2/3/4/5/6/7/8) [1]"
if ([string]::IsNullOrWhiteSpace($menuChoice)) { $menuChoice = "1" }

$doUser           = $false
$doApps           = $false
$doEssential      = $false
$doLibreOnly      = $false
$doAnyDeskOnly    = $false
$doTelegramOnly   = $false
$doTrio           = $false
$doWazuh          = $false
$doSysmon         = $false
$doUSBLock        = $false
$doScreenLock     = $false
$doMalwareBlock    = $false

$userSuccess      = $false
$appsSuccess      = $false
$essentialSuccess = $false
$libreSuccess     = $false
$anydeskSuccess   = $false
$telegramSuccess  = $false
$trioSuccess      = $false
$wazuhSuccess     = $false
$sysmonSuccess    = $false
$arSuccess        = $false
$usbLockSuccess   = $false
$screenLockSuccess = $false
$malwareBlockSuccess = $false

switch ($menuChoice) {
    "1" { $doUser = $true;  $doApps = $true;  $doWazuh = $true;  $doSysmon = $true;  $doUSBLock = $true;  $doScreenLock = $true;  $doMalwareBlock = $true }
    "2" { $doUser = $true;  $doApps = $false; $doWazuh = $false; $doSysmon = $false; $doUSBLock = $false; $doScreenLock = $false; $doMalwareBlock = $false }
    "3" { $doUser = $false; $doApps = $false; $doWazuh = $true;  $doSysmon = $true;  $doUSBLock = $false; $doScreenLock = $false; $doMalwareBlock = $true }
    "4" { $doEssential = $true }
    "5" { $doLibreOnly = $true }
    "6" { $doAnyDeskOnly = $true }
    "7" { $doTelegramOnly = $true }
    "8" { $doTrio = $true }
    default { $doUser = $true; $doApps = $true; $doWazuh = $true; $doSysmon = $true; $doUSBLock = $true; $doScreenLock = $true; $doMalwareBlock = $true }
}

# Override dengan parameter flags
if ($SkipUser)         { $doUser = $false }
if ($SkipApps)         { $doApps = $false }
if ($SkipWazuh)        { $doWazuh = $false }
if ($SkipSysmon)       { $doSysmon = $false }
if ($SkipUSBLock)      { $doUSBLock = $false }
if ($SkipScreenLock)   { $doScreenLock = $false }
if ($SkipMalwareBlock) { $doMalwareBlock = $false }
if ($LibreOnly)        { $doUser = $false; $doApps = $false; $doWazuh = $false; $doSysmon = $false; $doUSBLock = $false; $doScreenLock = $false; $doMalwareBlock = $false; $doLibreOnly = $true }
if ($AnyDeskOnly)      { $doUser = $false; $doApps = $false; $doWazuh = $false; $doSysmon = $false; $doUSBLock = $false; $doScreenLock = $false; $doMalwareBlock = $false; $doAnyDeskOnly = $true }
if ($TelegramOnly)     { $doUser = $false; $doApps = $false; $doWazuh = $false; $doSysmon = $false; $doUSBLock = $false; $doScreenLock = $false; $doMalwareBlock = $false; $doTelegramOnly = $true }
if ($TrioOnly)         { $doUser = $false; $doApps = $false; $doWazuh = $false; $doSysmon = $false; $doUSBLock = $false; $doScreenLock = $false; $doMalwareBlock = $false; $doTrio = $true }

# Override dengan parameter flags
if ($SkipUser)         { $doUser = $false }
if ($SkipApps)         { $doApps = $false }
if ($SkipWazuh)        { $doWazuh = $false }
if ($SkipSysmon)       { $doSysmon = $false }
if ($SkipUSBLock)      { $doUSBLock = $false }
if ($SkipScreenLock)   { $doScreenLock = $false }
if ($SkipMalwareBlock) { $doMalwareBlock = $false }

# ============================================================
# SECTION 0: STANDALONE APPS INSTALL (menu 4, 5, 6, 7, 8)
# ============================================================
if ($doEssential) {
    $essentialSuccess = Install-AppSet -Apps $AppsEssential -Title "INSTALL ESSENTIAL APPS (Telegram, LibreOffice, WhatsApp)"
}

if ($doLibreOnly) {
    $libreSuccess = Install-AppSet -Apps $AppLibreOnly -Title "INSTALL LIBREOFFICE"
}

if ($doAnyDeskOnly) {
    $anydeskSuccess = Install-AppSet -Apps $AppAnyDeskOnly -Title "INSTALL ANYDESK"
}

if ($doTelegramOnly) {
    $telegramSuccess = Install-AppSet -Apps $AppTelegramOnly -Title "INSTALL TELEGRAM DESKTOP"
}

if ($doTrio) {
    $trioSuccess = Install-AppSet -Apps $AppsTrio -Title "INSTALL PAKET (LibreOffice, AnyDesk, Telegram)"
}

# ============================================================
# SECTION 1: CREATE LOCAL USER
# ============================================================
if ($doUser) {

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  PART 1: CREATE LOCAL USER" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""

    # --- Username ---
    if (-not $Username) {
        $Username = ""
        while ([string]::IsNullOrWhiteSpace($Username)) {
            $Username = Read-Host "Username (tanpa spasi, contoh: budi.santoso)"
            if ([string]::IsNullOrWhiteSpace($Username)) {
                Write-Color "  Username tidak boleh kosong." "Red"
            }
        }
    }
    $Username = $Username.Trim() -replace '\s', ''
    $Username = $Username.ToLower()

    # Check existing
    $existingUser = Get-LocalUser -Name $Username -ErrorAction SilentlyContinue
    if ($existingUser) {
        Write-Color "[INFO] User '$Username' sudah ada." "Cyan"
        $reset = Read-Host "Reset password? (y/n)"
        if ($reset -ne "y" -and $reset -ne "Y") {
            Write-Color "[SKIP] Skip user creation." "DarkGray"
            $existingUser = $null
            $skipUserCreate = $true
        }
    }

    if (-not $skipUserCreate) {
        # --- Full Name ---
        if (-not $FullName) {
            Write-Host ""
            $FullName = Read-Host "Full Name / Nama Lengkap (opsional, Enter untuk skip)"
        }

        # --- Password ---
        Write-Host ""
        Write-Color "Password Requirements:" "Gray"
        Write-Color "  Minimal 8 karakter, campuran huruf besar/kecil/angka" "Gray"
        Write-Color "  Password TIDAK akan ditampilkan" "Gray"
        Write-Host ""

        while ($true) {
            $SecurePassword = Read-Host "Password" -AsSecureString
            $PlainPassword = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
                [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecurePassword)
            )

            if ($PlainPassword.Length -lt 1) {
                Write-Color "  Password tidak boleh kosong." "Red"
                continue
            }
            if ($PlainPassword.Length -lt 8) {
                Write-Color "  [WARN] Password kurang dari 8 karakter." "Yellow"
                $weak = Read-Host "  Lanjut? (y/n)"
                if ($weak -ne "y" -and $weak -ne "Y") { continue }
            }

            Write-Host ""
            $SecureConfirm = Read-Host "Konfirmasi Password" -AsSecureString
            $PlainConfirm = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
                [Runtime.InteropServices.Marshal]::SecureStringToBSTR($SecureConfirm)
            )
            if ($PlainPassword -ne $PlainConfirm) {
                Write-Color "  [ERROR] Password tidak cocok. Ulangi." "Red"
                Write-Host ""
                continue
            }
            $PlainConfirm = $null
            break
        }

        # --- Account Type ---
        Write-Host ""
        if ($MakeAdmin) {
            $AccountType = "Administrator"
            $GroupName = "Administrators"
        } else {
            Write-Color "Account Type:" "Gray"
            Write-Color "  [1] Standard User  (default - rekomendasi)" "Gray"
            Write-Color "  [2] Administrator" "Gray"
            Write-Host ""
            $typeChoice = Read-Host "Pilih (1/2) [1]"
            if ($typeChoice -eq "2") {
                $AccountType = "Administrator"
                $GroupName = "Administrators"
            } else {
                $AccountType = "Standard User"
                $GroupName = "Users"
            }
        }

        # --- Confirmation ---
        Write-Host ""
        Write-Color "--------------------------------------------" "Cyan"
        Write-Color "  Username:     $Username" "Green"
        if ($FullName) { Write-Color "  Full Name:    $FullName" "Green" }
        Write-Color "  Account Type: $AccountType" "Green"
        Write-Color "  Password:     [HIDDEN]" "Gray"
        Write-Color "  Expires:      Never" "Gray"
        Write-Color "--------------------------------------------" "Cyan"
        Write-Host ""
        $confirm = Read-Host "Buat akun ini? (y/n)"
        if ($confirm -ne "y" -and $confirm -ne "Y") {
            Write-Color "[SKIP] User creation dibatalkan." "DarkGray"
            $PlainPassword = $null
        } else {
            # --- Create ---
            Write-Host ""
            Write-Color "[USER] Creating account..." "Yellow"

            try {
                if ($existingUser) {
                    Set-LocalUser -Name $Username -Password $SecurePassword -PasswordNeverExpires $true
                    Write-Color "[OK] Password updated for '$Username'" "Green"
                } else {
                    $userParams = @{
                        Name                 = $Username
                        Password             = $SecurePassword
                        PasswordNeverExpires = $true
                        AccountNeverExpires  = $true
                    }
                    if ($FullName) {
                        $userParams["FullName"] = $FullName
                        $userParams["Description"] = "Local account - $FullName"
                    } else {
                        $userParams["Description"] = "Local account"
                    }
                    New-LocalUser @userParams -ErrorAction Stop | Out-Null
                    Write-Color "[OK] User '$Username' created" "Green"
                }
                $PlainPassword = $null

                # --- Add to group ---
                Write-Color "[USER] Adding to '$GroupName' group..." "Yellow"
                $alreadyMember = Get-LocalGroupMember -Group $GroupName -Member $Username -ErrorAction SilentlyContinue
                if (-not $alreadyMember) {
                    Add-LocalGroupMember -Group $GroupName -Member $Username -ErrorAction Stop
                }
                Write-Color "[OK] '$Username' -> $GroupName" "Green"

                # --- Enable ---
                Enable-LocalUser -Name $Username -ErrorAction SilentlyContinue

                Write-Host ""
                Write-Color "[DONE] User: $Username | Type: $AccountType" "Green"
                Write-Color "        Cek: Settings > Accounts > Other users" "Cyan"
                $userSuccess = $true

            } catch {
                Write-Color "[ERROR] $($_.Exception.Message)" "Red"
            }
        }
    }

    # Clear sensitive data
    [System.GC]::Collect()
    [System.GC]::WaitForPendingFinalizers()
}

# ============================================================
# SECTION 1B: INSTALL FULL APPS (menu 1) - Chrome, AnyDesk, Zoom
# ============================================================
if ($doApps) {
    $appsSuccess = Install-AppSet -Apps $AppsFull -Title "PART 1B: INSTALL APPS (Chrome, AnyDesk, Zoom)"
}

# ============================================================
# SECTION 2: INSTALL WAZUH AGENT
# ============================================================
if ($doWazuh) {

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  PART 2: INSTALL WAZUH AGENT" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""

    # --- Agent Name ---
    $AgentName = ""
    while ([string]::IsNullOrWhiteSpace($AgentName)) {
        $AgentName = Read-Host "Wazuh Agent Name (NIM_Nama)"
        if ([string]::IsNullOrWhiteSpace($AgentName)) {
            Write-Color "  Agent name tidak boleh kosong." "Red"
        }
    }

    # --- Agent Group ---
    Write-Host ""
    Write-Color "Available groups:" "Gray"
    $groupLine = ""
    for ($i = 0; $i -lt $Groups.Count; $i++) {
        $groupLine += "{0,-20}" -f $Groups[$i]
        if (($i + 1) % 4 -eq 0) {
            Write-Color "  $groupLine" "DarkGray"
            $groupLine = ""
        }
    }
    if ($groupLine) { Write-Color "  $groupLine" "DarkGray" }
    Write-Host ""

    $AgentGroup = Read-Host "Agent Group [default]"
    if ([string]::IsNullOrWhiteSpace($AgentGroup)) {
        $AgentGroup = "default"
    }

    # Case-insensitive match against known groups
    $matchedGroup = $Groups | Where-Object { $_ -ieq $AgentGroup }
    if ($matchedGroup) {
        $AgentGroup = $matchedGroup
    } else {
        Write-Color "[WARN] Group '$AgentGroup' tidak dikenal. Tetap lanjut? (mungkin akan error di server)" "Yellow"
        $override = Read-Host "Lanjut? (y/n)"
        if ($override -ne "y" -and $override -ne "Y") {
            Write-Color "Instalasi dibatalkan." "Red"
            Read-Host "Tekan Enter untuk keluar"
            exit 0
        }
    }

    # --- Confirmation ---
    Write-Host ""
    Write-Color "--------------------------------------------" "Cyan"
    Write-Color "  Agent Name:  $AgentName" "Green"
    Write-Color "  Group:       $AgentGroup" "Green"
    Write-Color "  Manager:     $WazuhManager" "Gray"
    Write-Color "  Version:     $WazuhVersion" "Gray"
    Write-Color "--------------------------------------------" "Cyan"
    Write-Host ""
    $confirm = Read-Host "Install Wazuh? (y/n)"
    if ($confirm -ne "y" -and $confirm -ne "Y") {
        Write-Color "[SKIP] Wazuh install dibatalkan." "DarkGray"
    } else {

        # --- Uninstall existing ---
        Write-Host ""
        Write-Color "[WAZUH] Checking existing agent..." "Yellow"
        $svc = Get-Service -Name "Wazuh" -ErrorAction SilentlyContinue
        if ($svc -or (Test-Path $WazuhInstallDir)) {
            Write-Host "  Existing agent found. Removing..."
            if ($svc -and $svc.Status -eq 'Running') {
                Stop-Service -Name "Wazuh" -Force -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 2
            }
            # Kill processes inside Wazuh directory to release file locks
            Get-Process | Where-Object { $_.Path -like "*ossec-agent*" } | Stop-Process -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 1

            if (Test-Path $MsiPath) {
                Start-Process msiexec.exe -ArgumentList "/x `"$MsiPath`" /q" -Wait -ErrorAction SilentlyContinue
            } else {
                $product = Get-WmiObject Win32_Product -Filter "Name LIKE '%Wazuh%'" -ErrorAction SilentlyContinue
                if ($product) { $product.Uninstall() | Out-Null }
            }
            Start-Sleep -Seconds 3
            if (Test-Path $WazuhInstallDir) {
                # Stop service again and kill processes just in case
                Stop-Service -Name "Wazuh" -Force -ErrorAction SilentlyContinue
                Get-Process | Where-Object { $_.Path -like "*ossec-agent*" } | Stop-Process -Force -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 2
                Remove-Item -Path $WazuhInstallDir -Recurse -Force -ErrorAction SilentlyContinue
                if (Test-Path $WazuhInstallDir) {
                    Write-Color "[WARN] Folder Wazuh lama tidak bisa dihapus sepenuhnya (file terkunci). Silakan restart PC." "Yellow"
                }
            }
            Write-Color "[OK] Existing agent removed" "Green"
        } else {
            Write-Color "[SKIP] No existing agent" "DarkGray"
        }

        # --- Download ---
        Write-Host ""
        $localMsiPaths = @(
            (Join-Path $PSScriptRoot "wazuh-agent.msi"),
            (Join-Path $PSScriptRoot "wazuh-agent-$WazuhVersion-1.msi"),
            $MsiPath
        )
        $localMsiFound = $false
        foreach ($p in $localMsiPaths) {
            if (Test-Path $p) {
                if ($p -ne $MsiPath) {
                    Copy-Item -Path $p -Destination $MsiPath -Force
                }
                $localMsiFound = $true
                break
            }
        }

        if ($localMsiFound) {
            $size = [math]::Round((Get-Item $MsiPath).Length / 1MB, 1)
            Write-Color "[OK] Menggunakan file lokal: Wazuh MSI ($size MB)" "Green"
        } else {
            Write-Color "[WAZUH] Downloading v$WazuhVersion..." "Yellow"
            try {
                if (Test-Path $MsiPath) { Remove-Item $MsiPath -Force }
                $ProgressPreference = 'SilentlyContinue'
                Invoke-WebRequest -Uri $MsiUrl -OutFile $MsiPath -UseBasicParsing
                $size = [math]::Round((Get-Item $MsiPath).Length / 1MB, 1)
                Write-Color "[OK] Downloaded ($size MB)" "Green"
            } catch {
                Write-Color "[ERROR] Download failed: $($_.Exception.Message)" "Red"
                $installFailed = $true
            }
        }

        # --- Install ---
        if (-not $installFailed) {
            Write-Host ""
            Write-Color "[WAZUH] Installing..." "Yellow"
            $installArgs = "/i `"$MsiPath`" /q " +
                "WAZUH_MANAGER=`"$WazuhManager`" " +
                "WAZUH_REGISTRATION_PASSWORD=`"$WazuhPassword`" " +
                "WAZUH_AGENT_GROUP=`"$AgentGroup`" " +
                "WAZUH_AGENT_NAME=`"$AgentName`""
            $result = Start-Process msiexec.exe -ArgumentList $installArgs -Wait -PassThru
            if ($result.ExitCode -ne 0) {
                Write-Color "[ERROR] Install failed (exit: $($result.ExitCode))" "Red"
                if ($result.ExitCode -eq 1603) {
                    Write-Color "        Tip 1603: Pastikan tidak ada antivirus yang memblokir, service Wazuh sudah benar-benar mati," "Yellow"
                    Write-Color "                  dan file di C:\Program Files (x86)\ossec-agent tidak sedang dikunci proses lain." "Yellow"
                }
            } else {
                Write-Color "[OK] Installation completed" "Green"
                $wazuhSuccess = $true

                # --- Start service ---
                Write-Host ""
                Write-Color "[WAZUH] Starting service..." "Yellow"
                Start-Sleep -Seconds 2
                try {
                    Start-Service -Name "Wazuh" -ErrorAction Stop
                    Start-Sleep -Seconds 3
                    $st = (Get-Service -Name "Wazuh").Status
                    Write-Color "[OK] Service: $st" "Green"
                } catch {
                    Start-Process net.exe -ArgumentList "start Wazuh" -Wait -NoNewWindow
                    Start-Sleep -Seconds 3
                }

                # --- Verify ---
                Write-Host ""
                Write-Color "[WAZUH] Verifying enrollment..." "Yellow"
                Start-Sleep -Seconds 5
                $logFile = "$WazuhInstallDir\ossec.log"
                if (Test-Path $logFile) {
                    $logs = Get-Content $logFile -Tail 15 -ErrorAction SilentlyContinue
                    $ok = $logs | Select-String -Pattern "Connected to|Accepted|Valid key"
                    if ($ok) {
                        Write-Color "[DONE] Agent enrolled and connected!" "Green"
                        $ok | ForEach-Object { Write-Color "  $_" "Gray" }
                    } else {
                        $err = $logs | Select-String -Pattern "ERROR|Invalid"
                        if ($err) {
                            Write-Color "[WARN] Issues detected:" "Yellow"
                            $err | ForEach-Object { Write-Color "  $_" "Red" }
                        } else {
                            Write-Color "[INFO] Check Dashboard for status." "Cyan"
                        }
                    }
                }
            }
        }
    }
}

# ============================================================
# SECTION 3: INSTALL SYSMON + ACTIVE RESPONSE
# ============================================================
if ($doSysmon) {

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  PART 3: SYSMON + ACTIVE RESPONSE" "Yellow"
    Write-Color "============================================" "Yellow"

    # --- Check if Wazuh is installed (needed for Active Response) ---
    if (-not (Test-Path $WazuhInstallDir)) {
        Write-Host ""
        Write-Color "[WARN] Wazuh agent belum terinstall!" "Yellow"
        Write-Color "       Active Response scripts butuh folder Wazuh." "Yellow"
        Write-Color "       Install Wazuh dulu, lalu jalankan ulang." "Yellow"
        $skipAR = $true
    } else {
        $skipAR = $false
    }

    # --- Check if Sysmon already installed ---
    $sysmonInstalled = $false
    $sysmonSvc = Get-Service -Name "Sysmon64" -ErrorAction SilentlyContinue
    if ($sysmonSvc) {
        Write-Host ""
        Write-Color "[INFO] Sysmon sudah terinstall (service: $($sysmonSvc.Status))" "Cyan"
        $reinstall = Read-Host "Reinstall/update Sysmon config? (y/n)"
        if ($reinstall -ne "y" -and $reinstall -ne "Y") {
            $sysmonInstalled = $true
            $sysmonSuccess = $true
        }
    }

    if (-not $sysmonInstalled) {
        # --- Check for local Sysmon.zip and config ---
        $localZip = Join-Path $PSScriptRoot "Sysmon.zip"
        $localConfig = Join-Path $PSScriptRoot "sysmonconfig-export.xml"
        $localSysmonFound = $false
        $localConfigFound = $false

        # Ensure temp sysmon dir exists
        if (-not (Test-Path $SysmonDir)) {
            New-Item -ItemType Directory -Path $SysmonDir -Force | Out-Null
        }

        if (Test-Path $localZip) {
            Copy-Item -Path $localZip -Destination "$SysmonDir\Sysmon.zip" -Force
            $localSysmonFound = $true
        }
        if (Test-Path $localConfig) {
            Copy-Item -Path $localConfig -Destination "$SysmonDir\sysmonconfig-export.xml" -Force
            $localConfigFound = $true
        }

        # --- Download Sysmon binary (official Microsoft Sysinternals) ---
        if ($localSysmonFound) {
            Write-Color "[OK] Menggunakan file lokal: Sysmon.zip" "Green"
            $sysmonZip = "$SysmonDir\Sysmon.zip"
        } else {
            Write-Host ""
            Write-Color "[SYSMON] Downloading Sysmon from Microsoft Sysinternals..." "Yellow"
            try {
                if (Test-Path $SysmonDir) { Remove-Item $SysmonDir -Recurse -Force }
                New-Item -ItemType Directory -Path $SysmonDir -Force | Out-Null

                $sysmonZip = "$SysmonDir\Sysmon.zip"
                $ProgressPreference = 'SilentlyContinue'
                Invoke-WebRequest -Uri $SysmonZipUrl -OutFile $sysmonZip -UseBasicParsing
                Write-Color "[OK] Downloaded Sysmon.zip" "Green"
            } catch {
                Write-Color "[ERROR] Download gagal: $($_.Exception.Message)" "Red"
                $sysmonFailed = $true
            }
        }

        # --- Download SwiftOnSecurity config (official GitHub) ---
        if ($localConfigFound) {
            Write-Color "[OK] Menggunakan file lokal: sysmonconfig-export.xml" "Green"
            $configPath = "$SysmonDir\sysmonconfig-export.xml"
        } else {
            if (-not $sysmonFailed) {
                Write-Color "[SYSMON] Downloading SwiftOnSecurity config..." "Yellow"
                try {
                    $configPath = "$SysmonDir\sysmonconfig-export.xml"
                    Invoke-WebRequest -Uri $SysmonConfigUrl -OutFile $configPath -UseBasicParsing
                    Write-Color "[OK] Downloaded sysmonconfig-export.xml" "Green"
                } catch {
                    Write-Color "[ERROR] Config download gagal: $($_.Exception.Message)" "Red"
                    $sysmonFailed = $true
                }
            }
        }

        if (-not $sysmonFailed) {
            # --- Extract ---
            Write-Host ""
            Write-Color "[SYSMON] Extracting..." "Yellow"
            try {
                Expand-Archive -Path $sysmonZip -DestinationPath $SysmonDir -Force

                $sysmonPath = "$SysmonDir\sysmon64.exe"
                if (-not (Test-Path $sysmonPath)) {
                    Write-Color "[ERROR] sysmon64.exe tidak ditemukan setelah extract" "Red"
                    $sysmonFailed = $true
                }
            } catch {
                Write-Color "[ERROR] Extract gagal: $($_.Exception.Message)" "Red"
                $sysmonFailed = $true
            }
        }

        if (-not $sysmonFailed -and (Test-Path $sysmonPath) -and (Test-Path $configPath)) {
            # --- Install Sysmon ---
            Write-Host ""
            Write-Color "[SYSMON] Installing Sysmon with config..." "Yellow"

            if ($sysmonSvc) {
                # Update existing config
                Write-Color "  Updating existing Sysmon config..." "DarkGray"
                $result = Start-Process -FilePath $sysmonPath -ArgumentList "-accepteula -c `"$configPath`"" -Wait -PassThru -NoNewWindow
            } else {
                # Fresh install
                $result = Start-Process -FilePath $sysmonPath -ArgumentList "-accepteula -i `"$configPath`"" -Wait -PassThru -NoNewWindow
            }

            # Handle driver registration lock or other errors by doing a force uninstall and retry
            if ($result.ExitCode -ne 0) {
                Write-Color "  [WARN] Sysmon install failed (exit: $($result.ExitCode)). Mencoba force uninstall lalu install ulang..." "Yellow"
                Start-Process -FilePath $sysmonPath -ArgumentList "-u force" -Wait -NoNewWindow | Out-Null
                Start-Sleep -Seconds 3
                # Retry fresh install
                $result = Start-Process -FilePath $sysmonPath -ArgumentList "-accepteula -i `"$configPath`"" -Wait -PassThru -NoNewWindow
            }

            if ($result.ExitCode -eq 0) {
                Write-Color "[OK] Sysmon installed successfully" "Green"
                $sysmonSuccess = $true

                # Verify service
                Start-Sleep -Seconds 2
                $sysmonCheck = Get-Service -Name "Sysmon64" -ErrorAction SilentlyContinue
                if ($sysmonCheck) {
                    Write-Color "[OK] Sysmon64 service: $($sysmonCheck.Status)" "Green"
                }
            } else {
                Write-Color "[ERROR] Sysmon install failed (exit: $($result.ExitCode))" "Red"
                if ($result.ExitCode -eq 1242) {
                    Write-Color "        Tip 1242: Driver SysmonDrv masih terdaftar di registry. Silakan restart PC untuk membersihkannya." "Yellow"
                }
            }
        }
    }

    # --- Active Response Scripts ---
    if (-not $skipAR) {
        Write-Host ""
        Write-Color "[AR] Deploying Active Response scripts..." "Yellow"

        # Matikan service Wazuh sementara agar file (misal firewall.cmd) tidak terkunci saat dicopy
        $wazuhSvcCheck = Get-Service -Name "Wazuh" -ErrorAction SilentlyContinue
        if ($wazuhSvcCheck -and $wazuhSvcCheck.Status -eq 'Running') {
            Write-Color "  Menghentikan service Wazuh sementara untuk menghindari file lock..." "DarkGray"
            Stop-Service -Name "Wazuh" -Force -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 3
        }

        # --- Check for local auto_respond.zip ---
        $localArZip = Join-Path $PSScriptRoot "auto_respond.zip"
        $localArFound = $false

        if (Test-Path $localArZip) {
            Copy-Item -Path $localArZip -Destination "$SysmonDir\auto_respond.zip" -Force
            $localArFound = $true
        }

        try {
            if ($localArFound) {
                Write-Color "[OK] Menggunakan file lokal: auto_respond.zip" "Green"
                $arZip = "$SysmonDir\auto_respond.zip"
            } else {
                # Download auto_respond.zip
                $arZip = "$SysmonDir\auto_respond.zip"
                $ProgressPreference = 'SilentlyContinue'

                Invoke-WebRequest -Uri $RespondZipUrl -OutFile $arZip -UseBasicParsing

                # Check for Google Drive confirm page
                $arInfo = Get-Item $arZip
                if ($arInfo.Length -lt 1000) {
                    $confirmUrl = "$RespondZipUrl&confirm=t"
                    Invoke-WebRequest -Uri $confirmUrl -OutFile $arZip -UseBasicParsing
                }
            }

            # Extract
            Expand-Archive -Path $arZip -DestinationPath $SysmonDir -Force

            # Find the 4 AR files
            $arFiles = @("firewall.cmd", "file-delete-bycti.cmd", "windowsfirewall.ps1", "deletefilebycti.ps1")
            $arSourceDir = Get-ChildItem -Path $SysmonDir -Recurse -Filter "firewall.cmd" | Select-Object -First 1
            if ($arSourceDir) {
                $arSourcePath = $arSourceDir.DirectoryName

                # Ensure target directory exists
                if (-not (Test-Path $ARDir)) {
                    New-Item -ItemType Directory -Path $ARDir -Force | Out-Null
                }

                # Copy each file
                foreach ($file in $arFiles) {
                    $srcFile = Join-Path $arSourcePath $file
                    if (Test-Path $srcFile) {
                        Copy-Item -Path $srcFile -Destination $ARDir -Force
                        Write-Color "  [OK] $file -> $ARDir" "Green"
                    } else {
                        Write-Color "  [WARN] $file tidak ditemukan" "Yellow"
                    }
                }

                Write-Color "[OK] Active Response scripts deployed" "Green"
                $arSuccess = $true
            } else {
                Write-Color "[ERROR] auto_respond folder tidak ditemukan di zip" "Red"
            }

        } catch {
            Write-Color "[ERROR] Active Response deploy gagal: $($_.Exception.Message)" "Red"
            Write-Color "       Download manual dari: https://s.id/sid-wazuh-respond" "Yellow"
        }
    }

    # --- Restart/Start Wazuh to pick up changes ---
    $wSvc = Get-Service -Name "Wazuh" -ErrorAction SilentlyContinue
    if (-not $skipAR -and $wSvc) {
        Write-Host ""
        Write-Color "[SYSMON] Starting/Restarting Wazuh service..." "Yellow"
        if ($wSvc.Status -eq 'Running') {
            Restart-Service -Name "Wazuh" -Force -ErrorAction SilentlyContinue
        } else {
            Start-Service -Name "Wazuh" -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 3
        $wazuhStatus = (Get-Service -Name "Wazuh").Status
        Write-Color "[OK] Wazuh service: $wazuhStatus" "Green"
    }

    # --- Cleanup ---
    if (Test-Path $SysmonDir) {
        Remove-Item -Path $SysmonDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    Write-Host ""
    Write-Color "[DONE] Sysmon + Active Response setup complete" "Green"
}

# ============================================================
# SECTION 4: USB REMOVABLE-STORAGE LOCKDOWN (ISO 27001 A.8.10)
# ============================================================
# Memblokir mounting flashdisk / USB mass-storage lewat registry
# policy resmi Windows (USBSTOR Start=4). Tidak memblokir mouse/
# keyboard/USB-hub - hanya kelas penyimpanan removable.
# Referensi kontrol: ISO/IEC 27001:2022 Annex A 8.10 (removable media),
# didukung A.8.7 (protection against malware) & A.8.12 (DLP).
if ($doUSBLock) {

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  PART 4: USB STORAGE LOCKDOWN (ISO 27001)" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""
    Write-Color "Kebijakan ini MEMBLOKIR flashdisk / USB flash drive & USB HDD/SSD" "Gray"
    Write-Color "eksternal agar tidak bisa mount di device ini." "Gray"
    Write-Color "Mouse, keyboard, dan charging TIDAK terpengaruh." "Gray"
    Write-Host ""

    $confirmUsb = Read-Host "Terapkan USB storage lockdown? (y/n) [y]"
    if ([string]::IsNullOrWhiteSpace($confirmUsb)) { $confirmUsb = "y" }

    if ($confirmUsb -ne "y" -and $confirmUsb -ne "Y") {
        Write-Color "[SKIP] USB lockdown dibatalkan." "DarkGray"
    } else {
        try {
            # --- Backup nilai lama untuk audit / rollback ---
            $backupDir = "$env:ProgramData\LabFleet-Provisioning"
            if (-not (Test-Path $backupDir)) {
                New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
            }
            $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
            $backupFile = "$backupDir\usb-policy-backup-$stamp.reg"
            reg export "HKLM\SYSTEM\CurrentControlSet\Services\USBSTOR" $backupFile /y 2>$null | Out-Null
            if (Test-Path $backupFile) {
                Write-Color "[OK] Backup policy lama: $backupFile" "Green"
            }

            # --- 1. Blokir USB mass storage driver (USBSTOR) ---
            # Start = 4 (Disabled) => driver flashdisk tidak dimuat
            Set-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR" `
                -Name "Start" -Value 4 -Type DWord -ErrorAction Stop
            Write-Color "[OK] USBSTOR driver disabled (Start=4)" "Green"

            # --- 2. Blokir USB HDD/SSD eksternal (UASP driver) ---
            $uaspStor = "HKLM:\SYSTEM\CurrentControlSet\Services\UASPStor"
            if (Test-Path $uaspStor) {
                Set-ItemProperty -Path $uaspStor -Name "Start" -Value 4 -Type DWord -ErrorAction SilentlyContinue
                Write-Color "[OK] UASPStor (USB HDD/SSD) disabled" "Green"
            }

            # --- 3. Policy tambahan: deny write + deny read removable (RemovableStorageDevices) ---
            $rsdBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\RemovableStorageDevices"
            $rsdClass = "$rsdBase\{53f5630d-b6bf-11d0-94f2-00a0c91efb8b}"  # GUID kelas removable disk
            if (-not (Test-Path $rsdClass)) {
                New-Item -Path $rsdClass -Force | Out-Null
            }
            Set-ItemProperty -Path $rsdClass -Name "Deny_Read"  -Value 1 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $rsdClass -Name "Deny_Write" -Value 1 -Type DWord -ErrorAction SilentlyContinue
            Set-ItemProperty -Path $rsdBase   -Name "Deny_All"   -Value 1 -Type DWord -ErrorAction SilentlyContinue
            Write-Color "[OK] Group Policy removable storage: Deny All" "Green"

            # --- 4. Cut off perangkat yang SUDAH tercolok (tanpa harus restart) ---
            # Stop service USBSTOR yang sedang jalan supaya flashdisk yang sudah
            # ke-mount langsung ter-eject saat script selesai.
            try {
                $usbSvc = Get-Service -Name "USBSTOR" -ErrorAction SilentlyContinue
                if ($usbSvc -and $usbSvc.Status -eq 'Running') {
                    Stop-Service -Name "USBSTOR" -Force -ErrorAction SilentlyContinue
                    Write-Color "[OK] Service USBSTOR aktif dihentikan (device tercolok di-cut)" "Green"
                }
            } catch {
                Write-Color "[INFO] USBSTOR service tidak bisa dihentikan live (efektif setelah restart)." "DarkGray"
            }

            # --- 5. SELF-VERIFY: baca-balik registry untuk BUKTI lockdown ter-set ---
            Write-Host ""
            Write-Color "[VERIFY] Membuktikan policy benar-benar ter-set..." "Yellow"
            $vFail = $false

            $vUsbstor = (Get-ItemProperty -Path "HKLM:\SYSTEM\CurrentControlSet\Services\USBSTOR" -Name "Start" -ErrorAction SilentlyContinue).Start
            if ($vUsbstor -eq 4) {
                Write-Color "  [PASS] USBSTOR Start = 4 (disabled)" "Green"
            } else {
                Write-Color "  [FAIL] USBSTOR Start = $vUsbstor (harusnya 4)" "Red"; $vFail = $true
            }

            $vDenyAll = (Get-ItemProperty -Path $rsdBase -Name "Deny_All" -ErrorAction SilentlyContinue).Deny_All
            if ($vDenyAll -eq 1) {
                Write-Color "  [PASS] RemovableStorageDevices Deny_All = 1" "Green"
            } else {
                Write-Color "  [FAIL] Deny_All = $vDenyAll (harusnya 1)" "Red"; $vFail = $true
            }

            if (-not $vFail) {
                Write-Host ""
                Write-Color "[DONE] USB storage lockdown AKTIF & terverifikasi." "Green"
                Write-Color "        Flashdisk baru tidak akan mount." "Cyan"
                Write-Color "        >> WAJIB RESTART PC <<, lalu colok flashdisk untuk tes akhir:" "Cyan"
                Write-Color "        harusnya TIDAK muncul di File Explorer / This PC." "Cyan"
                Write-Color "        Rollback: jalankan provision-laptop.ps1 -UnlockUSB" "DarkGray"
                $usbLockSuccess = $true
            } else {
                Write-Host ""
                Write-Color "[WARN] Sebagian policy GAGAL ter-set. Cek apakah dijalankan" "Red"
                Write-Color "        sebagai Administrator & tidak di-override GPO domain." "Red"
                $usbLockSuccess = $false
            }

        } catch {
            Write-Color "[ERROR] USB lockdown gagal: $($_.Exception.Message)" "Red"
        }
    }
}

# ============================================================
# SECTION 5: SCREEN AUTO-LOCK / TIMEOUT (ISO 27001 A.7.7 / A.8.1)
# ============================================================
# Set screensaver aktif + password-on-resume + idle timeout, plus
# machine-wide inactivity limit lewat policy resmi Windows.
# Kontrol: ISO/IEC 27001:2022 A.7.7 (clear desk & clear screen)
# & A.8.1 (user endpoint devices).
if ($doScreenLock) {

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  PART 5: SCREEN AUTO-LOCK (ISO 27001)" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""
    Write-Color "Layar akan otomatis terkunci (butuh password) setelah idle." "Gray"
    Write-Host ""

    # --- Input timeout (default 10 menit) ---
    $timeoutMin = Read-Host "Timeout auto-lock dalam menit [10]"
    if ([string]::IsNullOrWhiteSpace($timeoutMin)) { $timeoutMin = "10" }
    $tmInt = 0
    if (-not [int]::TryParse($timeoutMin, [ref]$tmInt) -or $tmInt -lt 1 -or $tmInt -gt 60) {
        Write-Color "[WARN] Input tidak valid, pakai default 10 menit." "Yellow"
        $tmInt = 10
    }
    $timeoutSec = $tmInt * 60

    try {
        # --- 1. Machine-wide inactivity limit (policy resmi, berlaku semua user) ---
        $sysPol = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
        if (-not (Test-Path $sysPol)) { New-Item -Path $sysPol -Force | Out-Null }
        Set-ItemProperty -Path $sysPol -Name "InactivityTimeoutSecs" -Value $timeoutSec -Type DWord -ErrorAction Stop
        Write-Color "[OK] InactivityTimeoutSecs = $timeoutSec ($tmInt menit)" "Green"

        # --- 2. Screensaver + lock-on-resume untuk user (default + current) ---
        # HKU default (.DEFAULT) supaya user baru ikut kebijakan
        $desktopKeys = @("Registry::HKEY_USERS\.DEFAULT\Control Panel\Desktop")
        # current user hive
        $desktopKeys += "HKCU:\Control Panel\Desktop"
        foreach ($dk in $desktopKeys) {
            try {
                if (-not (Test-Path $dk)) { New-Item -Path $dk -Force | Out-Null }
                Set-ItemProperty -Path $dk -Name "ScreenSaveActive"  -Value "1" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $dk -Name "ScreenSaverIsSecure" -Value "1" -ErrorAction SilentlyContinue
                Set-ItemProperty -Path $dk -Name "ScreenSaveTimeOut" -Value "$timeoutSec" -ErrorAction SilentlyContinue
                # Pastikan ada screensaver module supaya timeout memicu lock
                $existingScr = (Get-ItemProperty -Path $dk -Name "SCRNSAVE.EXE" -ErrorAction SilentlyContinue)."SCRNSAVE.EXE"
                if ([string]::IsNullOrWhiteSpace($existingScr)) {
                    Set-ItemProperty -Path $dk -Name "SCRNSAVE.EXE" -Value "scrnsave.scr" -ErrorAction SilentlyContinue
                }
            } catch {}
        }
        Write-Color "[OK] Screensaver secure + lock-on-resume aktif" "Green"

        # --- 3. Power: layar & sleep saat idle (AC & battery) via powercfg ---
        # monitor timeout = timeout lock; sleep sedikit lebih lama
        powercfg /change monitor-timeout-ac  $tmInt        2>$null
        powercfg /change monitor-timeout-dc  $tmInt        2>$null
        powercfg /change standby-timeout-ac  ($tmInt + 5)  2>$null
        powercfg /change standby-timeout-dc  ($tmInt + 5)  2>$null
        # Wajib password saat wake
        powercfg /setacvalueindex SCHEME_CURRENT SUB_NONE CONSOLELOCK 1 2>$null
        Write-Color "[OK] Power plan: layar off $tmInt menit (AC/DC)" "Green"

        # --- 4. SELF-VERIFY ---
        Write-Host ""
        Write-Color "[VERIFY] Membuktikan policy screen-lock ter-set..." "Yellow"
        $sFail = $false
        $vTimeout = (Get-ItemProperty -Path $sysPol -Name "InactivityTimeoutSecs" -ErrorAction SilentlyContinue).InactivityTimeoutSecs
        if ($vTimeout -eq $timeoutSec) {
            Write-Color "  [PASS] InactivityTimeoutSecs = $vTimeout" "Green"
        } else {
            Write-Color "  [FAIL] InactivityTimeoutSecs = $vTimeout (harusnya $timeoutSec)" "Red"; $sFail = $true
        }
        $vSecure = (Get-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "ScreenSaverIsSecure" -ErrorAction SilentlyContinue).ScreenSaverIsSecure
        if ($vSecure -eq "1") {
            Write-Color "  [PASS] ScreenSaverIsSecure = 1 (butuh password)" "Green"
        } else {
            Write-Color "  [WARN] ScreenSaverIsSecure = $vSecure (cek manual)" "Yellow"
        }

        if (-not $sFail) {
            Write-Host ""
            Write-Color "[DONE] Screen auto-lock AKTIF & terverifikasi ($tmInt menit)." "Green"
            Write-Color "        Efektif penuh setelah logout/restart." "Cyan"
            $screenLockSuccess = $true
        } else {
            $screenLockSuccess = $false
        }

    } catch {
        Write-Color "[ERROR] Screen-lock gagal: $($_.Exception.Message)" "Red"
    }
}

# ============================================================
# SECTION 6: MALWARE DOMAIN BLOCKLIST (ISO 27001 A.8.7)
# ============================================================
# Sinkhole domain malware/C2 ke 0.0.0.0 di hosts file (OS-level,
# semua browser & aplikasi). Feed murni threat dari abuse.ch
# (URLhaus + ThreatFox) - bukan ads/phishing, false-positive rendah.
# Auto-refresh mingguan via Scheduled Task. Blok dibungkus marker
# supaya idempotent & mudah di-rollback (-UnblockMalware).
# Kontrol: ISO/IEC 27001:2022 A.8.7 (protection against malware),
# menopang A.8.23 (web filtering).
if ($doMalwareBlock) {

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  PART 6: MALWARE DOMAIN BLOCK (ISO 27001)" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""
    Write-Color "Blokir domain malware/C2 (abuse.ch URLhaus + ThreatFox) di level OS." "Gray"
    Write-Color "Sinkhole 0.0.0.0 - semua browser & aplikasi. Mouse/keyboard/normal web tetap jalan." "Gray"
    Write-Host ""

    $confirmMw = Read-Host "Terapkan malware domain block? (y/n) [y]"
    if ([string]::IsNullOrWhiteSpace($confirmMw)) { $confirmMw = "y" }

    if ($confirmMw -ne "y" -and $confirmMw -ne "Y") {
        Write-Color "[SKIP] Malware block dibatalkan." "DarkGray"
    } else {
        try {
            if (-not (Test-Path $MalwareCacheDir)) {
                New-Item -Path $MalwareCacheDir -ItemType Directory -Force | Out-Null
            }

            # --- 1. Download & parse feeds ---
            Write-Color "[MALWARE] Mengunduh feed dari abuse.ch..." "Yellow"
            $ProgressPreference = 'SilentlyContinue'
            $domains = New-Object System.Collections.Generic.HashSet[string]
            $feedOk = $false
            foreach ($feed in $MalwareFeeds) {
                try {
                    $resp = Invoke-WebRequest -Uri $feed -UseBasicParsing -TimeoutSec 60
                    $feedOk = $true
                    foreach ($ln in ($resp.Content -split "`n")) {
                        $t = $ln.Trim()
                        if ($t -eq "" -or $t.StartsWith("#")) { continue }
                        # format hosts: "127.0.0.1 domain" atau "0.0.0.0 domain"
                        $parts = $t -split '\s+'
                        if ($parts.Count -ge 2) {
                            $d = $parts[1].Trim().ToLower()
                            if ($d -and $d -ne "localhost" -and $d -notmatch '^[0-9\.]+$') {
                                [void]$domains.Add($d)
                            }
                        }
                    }
                    Write-Color "  [OK] $feed" "DarkGray"
                } catch {
                    Write-Color "  [WARN] Gagal unduh: $feed ($($_.Exception.Message))" "Yellow"
                }
            }

            if (-not $feedOk -or $domains.Count -eq 0) {
                Write-Color "[ERROR] Tidak ada domain yang berhasil diunduh. Lewati." "Red"
            } else {
                Write-Color "[OK] $($domains.Count) domain malware unik terkumpul" "Green"

                # --- 2. Tulis ke hosts (idempotent, dibungkus marker) ---
                Write-Color "[MALWARE] Menulis ke hosts file..." "Yellow"
                $existing = @()
                if (Test-Path $HostsPath) { $existing = Get-Content $HostsPath -ErrorAction SilentlyContinue }
                # Buang blok lama kita
                $clean = New-Object System.Collections.Generic.List[string]
                $inBlk = $false
                foreach ($line in $existing) {
                    if ($line -eq $MalwareMarkerBeg) { $inBlk = $true; continue }
                    if ($line -eq $MalwareMarkerEnd) { $inBlk = $false; continue }
                    if (-not $inBlk) { $clean.Add($line) }
                }
                # Backup sekali
                $bkp = "$MalwareCacheDir\hosts-backup-$(Get-Date -Format 'yyyyMMdd-HHmmss').txt"
                Copy-Item -Path $HostsPath -Destination $bkp -Force -ErrorAction SilentlyContinue

                $newContent = New-Object System.Collections.Generic.List[string]
                $newContent.AddRange($clean)
                $newContent.Add($MalwareMarkerBeg)
                $newContent.Add("# Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm') | Source: abuse.ch URLhaus+ThreatFox | Count: $($domains.Count)")
                foreach ($d in $domains) { $newContent.Add("0.0.0.0 $d") }
                $newContent.Add($MalwareMarkerEnd)
                Set-Content -Path $HostsPath -Value $newContent -Encoding ASCII -ErrorAction Stop
                Write-Color "[OK] $($domains.Count) domain di-sinkhole ke 0.0.0.0" "Green"
                Write-Color "     Backup hosts: $bkp" "DarkGray"

                ipconfig /flushdns | Out-Null

                # --- 3. Buat script refresh + Scheduled Task mingguan ---
                Write-Color "[MALWARE] Membuat auto-refresh mingguan..." "Yellow"
                $refreshScript = @'
# Auto-refresh LabFleet malware blocklist (abuse.ch)
$feeds = @(
    "https://urlhaus.abuse.ch/downloads/hostfile/",
    "https://threatfox.abuse.ch/downloads/hostfile/"
)
$hosts = "$env:SystemRoot\System32\drivers\etc\hosts"
$beg = "# === LAB MALWARE BLOCKLIST BEGIN (ISO 27001 A.8.7) ==="
$end = "# === LAB MALWARE BLOCKLIST END ==="
$ProgressPreference = 'SilentlyContinue'
$domains = New-Object System.Collections.Generic.HashSet[string]
$ok = $false
foreach ($f in $feeds) {
    try {
        $r = Invoke-WebRequest -Uri $f -UseBasicParsing -TimeoutSec 60
        $ok = $true
        foreach ($ln in ($r.Content -split "`n")) {
            $t = $ln.Trim()
            if ($t -eq "" -or $t.StartsWith("#")) { continue }
            $p = $t -split '\s+'
            if ($p.Count -ge 2) {
                $d = $p[1].Trim().ToLower()
                if ($d -and $d -ne "localhost" -and $d -notmatch '^[0-9\.]+$') { [void]$domains.Add($d) }
            }
        }
    } catch {}
}
if ($ok -and $domains.Count -gt 0) {
    $ex = Get-Content $hosts -ErrorAction SilentlyContinue
    $clean = New-Object System.Collections.Generic.List[string]
    $in = $false
    foreach ($l in $ex) {
        if ($l -eq $beg) { $in = $true; continue }
        if ($l -eq $end) { $in = $false; continue }
        if (-not $in) { $clean.Add($l) }
    }
    $nc = New-Object System.Collections.Generic.List[string]
    $nc.AddRange($clean); $nc.Add($beg)
    $nc.Add("# Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm') | Count: $($domains.Count)")
    foreach ($d in $domains) { $nc.Add("0.0.0.0 $d") }
    $nc.Add($end)
    Set-Content -Path $hosts -Value $nc -Encoding ASCII
    ipconfig /flushdns | Out-Null
}
'@
                Set-Content -Path $MalwareRefreshPS -Value $refreshScript -Encoding UTF8 -ErrorAction Stop

                $existingTask = Get-ScheduledTask -TaskName $MalwareTaskName -ErrorAction SilentlyContinue
                if ($existingTask) {
                    Unregister-ScheduledTask -TaskName $MalwareTaskName -Confirm:$false -ErrorAction SilentlyContinue
                }
                $action  = New-ScheduledTaskAction -Execute "powershell.exe" `
                    -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$MalwareRefreshPS`""
                $trigger = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Monday -At 3am
                $principal = New-ScheduledTaskPrincipal -UserId "SYSTEM" -LogonType ServiceAccount -RunLevel Highest
                $settings  = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopOnIdleEnd `
                    -RunOnlyIfNetworkAvailable
                Register-ScheduledTask -TaskName $MalwareTaskName -Action $action -Trigger $trigger `
                    -Principal $principal -Settings $settings -Description "LabFleet malware domain blocklist auto-refresh (ISO 27001 A.8.7)" | Out-Null
                Write-Color "[OK] Scheduled Task '$MalwareTaskName' aktif (mingguan, Senin 03:00)" "Green"

                # --- 4. SELF-VERIFY ---
                Write-Host ""
                Write-Color "[VERIFY] Membuktikan blok aktif di hosts..." "Yellow"
                $verifyHosts = Get-Content $HostsPath -ErrorAction SilentlyContinue
                $blockCount = ($verifyHosts | Where-Object { $_ -match '^0\.0\.0\.0\s' }).Count
                $hasBeg = $verifyHosts -contains $MalwareMarkerBeg
                $taskCheck = Get-ScheduledTask -TaskName $MalwareTaskName -ErrorAction SilentlyContinue
                if ($hasBeg -and $blockCount -gt 0) {
                    Write-Color "  [PASS] Blok marker ada, $blockCount domain di-sinkhole" "Green"
                } else {
                    Write-Color "  [FAIL] Blok tidak terverifikasi di hosts" "Red"
                }
                if ($taskCheck) {
                    Write-Color "  [PASS] Scheduled Task terdaftar" "Green"
                } else {
                    Write-Color "  [WARN] Scheduled Task tidak terdaftar" "Yellow"
                }

                if ($hasBeg -and $blockCount -gt 0) {
                    Write-Host ""
                    Write-Color "[DONE] Malware domain block AKTIF & terverifikasi." "Green"
                    Write-Color "        Rollback: .\provision-laptop.ps1 -UnblockMalware" "Cyan"
                    $malwareBlockSuccess = $true
                }
            }
        } catch {
            Write-Color "[ERROR] Malware block gagal: $($_.Exception.Message)" "Red"
        }
    }
}

# ============================================================
# SUMMARY
# ============================================================
Write-Host ""
Write-Color "============================================" "Cyan"
Write-Color "  Provisioning Status" "Cyan"
Write-Color "============================================" "Cyan"
if ($doUser) {
    if ($userSuccess) {
        Write-Color "  [OK] Local user created" "Green"
    } else {
        Write-Color "  [FAILED] Local user creation failed" "Red"
    }
}
if ($doApps) {
    if ($appsSuccess) {
        Write-Color "  [OK] Apps installed (Chrome, AnyDesk, Zoom)" "Green"
    } else {
        Write-Color "  [FAILED/PARTIAL] Apps install (Chrome, AnyDesk, Zoom)" "Red"
    }
}
if ($doEssential) {
    if ($essentialSuccess) {
        Write-Color "  [OK] Essential apps installed (Telegram, LibreOffice, WhatsApp)" "Green"
    } else {
        Write-Color "  [FAILED/PARTIAL] Essential apps (Telegram, LibreOffice, WhatsApp)" "Red"
    }
}
if ($doLibreOnly) {
    if ($libreSuccess) {
        Write-Color "  [OK] LibreOffice installed" "Green"
    } else {
        Write-Color "  [FAILED] LibreOffice install failed" "Red"
    }
}
if ($doAnyDeskOnly) {
    if ($anydeskSuccess) {
        Write-Color "  [OK] AnyDesk installed" "Green"
    } else {
        Write-Color "  [FAILED] AnyDesk install failed" "Red"
    }
}
if ($doTelegramOnly) {
    if ($telegramSuccess) {
        Write-Color "  [OK] Telegram Desktop installed" "Green"
    } else {
        Write-Color "  [FAILED] Telegram Desktop install failed" "Red"
    }
}
if ($doTrio) {
    if ($trioSuccess) {
        Write-Color "  [OK] Paket installed (LibreOffice, AnyDesk, Telegram)" "Green"
    } else {
        Write-Color "  [FAILED/PARTIAL] Paket install (LibreOffice, AnyDesk, Telegram)" "Red"
    }
}
if ($doWazuh) {
    if ($wazuhSuccess) {
        Write-Color "  [OK] Wazuh agent installed" "Green"
    } else {
        Write-Color "  [FAILED] Wazuh agent installation failed" "Red"
    }
}
if ($doSysmon) {
    $sysmonAndArOk = $sysmonSuccess
    if (-not $skipAR) {
        $sysmonAndArOk = $sysmonSuccess -and $arSuccess
    }
    if ($sysmonAndArOk) {
        Write-Color "  [OK] Sysmon + Active Response installed" "Green"
    } else {
        Write-Color "  [FAILED] Sysmon + Active Response installation failed" "Red"
    }
}
if ($doUSBLock) {
    if ($usbLockSuccess) {
        Write-Color "  [OK] USB storage lockdown (ISO 27001 A.8.10)" "Green"
    } else {
        Write-Color "  [FAILED/SKIP] USB storage lockdown" "Red"
    }
}
if ($doScreenLock) {
    if ($screenLockSuccess) {
        Write-Color "  [OK] Screen auto-lock (ISO 27001 A.7.7)" "Green"
    } else {
        Write-Color "  [FAILED/SKIP] Screen auto-lock" "Red"
    }
}
if ($doMalwareBlock) {
    if ($malwareBlockSuccess) {
        Write-Color "  [OK] Malware domain block (ISO 27001 A.8.7)" "Green"
    } else {
        Write-Color "  [FAILED/SKIP] Malware domain block" "Red"
    }
}
Write-Color "" "Cyan"
Write-Color "  Dashboard: https://wazuh-dashboard.lab.example/" "Gray"
Write-Color "============================================" "Cyan"
Write-Host ""
Read-Host "Tekan Enter untuk keluar"
