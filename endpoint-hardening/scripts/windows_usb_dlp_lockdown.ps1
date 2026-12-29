<#
.SYNOPSIS
    IT Provisioning - LabFleet (Windows 11) - Mode TANPA User Lokal + Blokir USB
.DESCRIPTION
    All-in-one script untuk setup laptop karyawan baru TANPA membuat local user account.
    Cocok untuk laptop yang login-nya pakai Microsoft Account / Azure AD / akun LabFleet.

    Yang dikerjakan:
      1. OPTIONAL: Blokir USB Mass Storage (registry Write Protect) - bisa dipilih ya/tidak
      2. Install Wazuh agent (+ Sysmon + Active Response)
      3. Verifikasi + ringkasan

    Fitur:
      - Menu interaktif: pilih mau blokir USB atau tidak
      - Wazuh: uninstall versi lama -> download MSI -> install -> enroll -> verifikasi
      - Sysmon + Active Response: auto-download, install, deploy AR scripts
      - Tidak menyentuh user account sama sekali (tidak ada New-LocalUser)
.EXAMPLE
    .\provision-nouser-usb.ps1
    .\provision-nouser-usb.ps1 -SkipUsbBlock
    .\provision-nouser-usb.ps1 -SkipWazuh -SkipSysmon
#>

param (
    [switch]$SkipWazuh,
    [switch]$SkipSysmon,
    [switch]$SkipUsbBlock
)

# ============================================================
# CONFIGURATION
# ============================================================
$WazuhVersion    = "4.14.4"
$MsiUrl          = "https://packages.wazuh.com/4.x/windows/wazuh-agent-$WazuhVersion-1.msi"
$WazuhManager    = $env:WAZUH_MANAGER
$WazuhPassword   = $env:WAZUH_REGISTRATION_PASSWORD
if (-not $SkipWazuh -and (-not $WazuhManager -or -not $WazuhPassword)) {
    Write-Error "Set env WAZUH_MANAGER dan WAZUH_REGISTRATION_PASSWORD dulu (atau pakai -SkipWazuh)."
    exit 1
}
$WazuhInstallDir = "${env:ProgramFiles(x86)}\ossec-agent"
$MsiPath         = "$env:TEMP\wazuh-agent.msi"

# USB Block registry key (applies to ALL users, machine-wide)
$UsbRegPath  = "HKLM:\SYSTEM\CurrentControlSet\Control\StorageDevicePolicies"
$UsbRegName  = "WriteProtect"
$UsbRegValue = 1

# Sysmon + Active Response (official sources)
$SysmonZipUrl    = "https://download.sysinternals.com/files/Sysmon.zip"
$SysmonConfigUrl = "https://raw.githubusercontent.com/SwiftOnSecurity/sysmon-config/master/sysmonconfig-export.xml"
$RespondZipUrl   = $env:AR_ZIP_URL   # URL to your own auto_respond.zip
$SysmonDir       = "$env:TEMP\sysmon-install"
$ARDir           = "$WazuhInstallDir\active-response\bin"

$Groups = @(
    "default", "Finance", "HR", "Engineering", "Sales", "IT"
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
    Write-Color "  Mode: TANPA Local User + Opsi Blokir USB" "Cyan"
    Write-Color "============================================" "Cyan"
    Write-Host ""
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
# MAIN MENU
# ============================================================
Write-Host ""
Write-Color "Pilih mode:" "Yellow"
Write-Host ""
Write-Color "  [1] Wazuh + Sysmon + Blokir USB" "White"
Write-Color "      Install Wazuh agent + Sysmon + Active Response + Blokir USB Mass Storage" "DarkGray"
Write-Host ""
Write-Color "  [2] Wazuh + Sysmon saja (TANPA blokir USB)" "White"
Write-Color "      Install Wazuh agent + Sysmon + Active Response" "DarkGray"
Write-Host ""
Write-Color "  [3] Blokir USB saja" "White"
Write-Color "      Hanya set registry WriteProtect (tidak install apa pun)" "DarkGray"
Write-Host ""
$menuChoice = Read-Host "Pilih (1/2/3) [1]"
if ([string]::IsNullOrWhiteSpace($menuChoice)) { $menuChoice = "1" }

$doWazuh     = $false
$doSysmon    = $false
$doUsbBlock  = $false

switch ($menuChoice) {
    "1" { $doWazuh = $true;  $doSysmon = $true;  $doUsbBlock = $true }
    "2" { $doWazuh = $true;  $doSysmon = $true;  $doUsbBlock = $false }
    "3" { $doWazuh = $false; $doSysmon = $false; $doUsbBlock = $true }
    default { $doWazuh = $true; $doSysmon = $true; $doUsbBlock = $true }
}

# Override dengan parameter flags
if ($SkipWazuh)    { $doWazuh = $false }
if ($SkipSysmon)   { $doSysmon = $false }
if ($SkipUsbBlock) { $doUsbBlock = $false }

# ============================================================
# SECTION 1: BLOCK USB MASS STORAGE (registry write protect)
# ============================================================
if ($doUsbBlock) {

    Write-Host ""
    Write-Color "============================================" "Yellow"
    Write-Color "  PART 1: BLOCK USB MASS STORAGE" "Yellow"
    Write-Color "============================================" "Yellow"
    Write-Host ""

    Write-Color "Catatan penting:" "Gray"
    Write-Color "  - Ini membuat USB flashdisk/drive eksternal menjadi READ-ONLY" "Gray"
    Write-Color "    (data tetap bisa dibaca, TIDAK bisa ditulis)" "Gray"
    Write-Color "  - Keyboard/mouse/headset USB TIDAK terpengaruh" "Gray"
    Write-Color "  - Berlaku untuk SEMUA user di laptop ini" "Gray"
    Write-Color "  - Untuk membuka blokir: set registry WriteProtect = 0" "Gray"
    Write-Host ""

    $confirm = Read-Host "Blokir USB Mass Storage sekarang? (y/n)"
    if ($confirm -ne "y" -and $confirm -ne "Y") {
        Write-Color "[SKIP] USB block dibatalkan." "DarkGray"
        $doUsbBlock = $false
    } else {
        try {
            if (-not (Test-Path $UsbRegPath)) {
                New-Item -Path $UsbRegPath -Force | Out-Null
            }
            New-ItemProperty -Path $UsbRegPath -Name $UsbRegName -Value $UsbRegValue -PropertyType DWord -Force | Out-Null
            Write-Color "[OK] USB Mass Storage di-BLOKIR (WriteProtect = 1)" "Green"
            Write-Color "     Berlaku setelah reboot / tanpa reboot untuk device baru" "Cyan"
        } catch {
            Write-Color "[ERROR] Gagal set registry: $($_.Exception.Message)" "Red"
        }
    }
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
            if (Test-Path $MsiPath) {
                Start-Process msiexec.exe -ArgumentList "/x `"$MsiPath`" /q" -Wait -ErrorAction SilentlyContinue
            } else {
                $product = Get-WmiObject Win32_Product -Filter "Name LIKE '%Wazuh%'" -ErrorAction SilentlyContinue
                if ($product) { $product.Uninstall() | Out-Null }
            }
            Start-Sleep -Seconds 3
            if (Test-Path $WazuhInstallDir) {
                Remove-Item -Path $WazuhInstallDir -Recurse -Force -ErrorAction SilentlyContinue
            }
            Write-Color "[OK] Existing agent removed" "Green"
        } else {
            Write-Color "[SKIP] No existing agent" "DarkGray"
        }

        # --- Download ---
        Write-Host ""
        Write-Color "[WAZUH] Downloading v$WazuhVersion..." "Yellow"
        $installFailed = $false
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
            } else {
                Write-Color "[OK] Installation completed" "Green"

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
    $skipAR = $false
    if (-not (Test-Path $WazuhInstallDir)) {
        Write-Host ""
        Write-Color "[WARN] Wazuh agent belum terinstall!" "Yellow"
        Write-Color "       Active Response scripts butuh folder Wazuh." "Yellow"
        Write-Color "       Install Wazuh dulu, lalu jalankan ulang." "Yellow"
        $skipAR = $true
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
        }
    }

    if (-not $sysmonInstalled) {
        # --- Download Sysmon binary ---
        $sysmonFailed = $false
        $sysmonPath = ""
        $configPath = ""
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

        # --- Download SwiftOnSecurity config ---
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
                Write-Color "  Updating existing Sysmon config..." "DarkGray"
                $result = Start-Process -FilePath $sysmonPath -ArgumentList "-accepteula -c `"$configPath`"" -Wait -PassThru -NoNewWindow
            } else {
                $result = Start-Process -FilePath $sysmonPath -ArgumentList "-accepteula -i `"$configPath`"" -Wait -PassThru -NoNewWindow
            }

            if ($result.ExitCode -eq 0) {
                Write-Color "[OK] Sysmon installed successfully" "Green"

                Start-Sleep -Seconds 2
                $sysmonCheck = Get-Service -Name "Sysmon64" -ErrorAction SilentlyContinue
                if ($sysmonCheck) {
                    Write-Color "[OK] Sysmon64 service: $($sysmonCheck.Status)" "Green"
                }
            } else {
                Write-Color "[ERROR] Sysmon install failed (exit: $($result.ExitCode))" "Red"
            }
        }
    }

    # --- Active Response Scripts ---
    if (-not $skipAR) {
        Write-Host ""
        Write-Color "[AR] Deploying Active Response scripts..." "Yellow"

        try {
            $arZip = "$SysmonDir\auto_respond.zip"
            $ProgressPreference = 'SilentlyContinue'

            Invoke-WebRequest -Uri $RespondZipUrl -OutFile $arZip -UseBasicParsing

            $arInfo = Get-Item $arZip
            if ($arInfo.Length -lt 1000) {
                $confirmUrl = "$RespondZipUrl&confirm=t"
                Invoke-WebRequest -Uri $confirmUrl -OutFile $arZip -UseBasicParsing
            }

            Expand-Archive -Path $arZip -DestinationPath $SysmonDir -Force

            $arFiles = @("firewall.cmd", "file-delete-bycti.cmd", "windowsfirewall.ps1", "deletefilebycti.ps1")
            $arSourceDir = Get-ChildItem -Path $SysmonDir -Recurse -Filter "firewall.cmd" | Select-Object -First 1
            if ($arSourceDir) {
                $arSourcePath = $arSourceDir.DirectoryName

                if (-not (Test-Path $ARDir)) {
                    New-Item -ItemType Directory -Path $ARDir -Force | Out-Null
                }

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
            } else {
                Write-Color "[ERROR] auto_respond folder tidak ditemukan di zip" "Red"
            }

        } catch {
            Write-Color "[ERROR] Active Response deploy gagal: $($_.Exception.Message)" "Red"
            Write-Color "       Download manual dari: https://s.id/sid-wazuh-respond" "Yellow"
        }
    }

    # --- Restart Wazuh to pick up changes ---
    if (-not $skipAR -and (Get-Service -Name "Wazuh" -ErrorAction SilentlyContinue)) {
        Write-Host ""
        Write-Color "[SYSMON] Restarting Wazuh service..." "Yellow"
        Restart-Service -Name "Wazuh" -Force -ErrorAction SilentlyContinue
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
# SUMMARY
# ============================================================
Write-Host ""
Write-Color "============================================" "Cyan"
Write-Color "  Provisioning Complete" "Cyan"
Write-Color "============================================" "Cyan"
if ($doUsbBlock) { Write-Color "  [OK] USB Mass Storage BLOKIR (write-protect)" "Green" }
if ($doWazuh)    { Write-Color "  [OK] Wazuh agent installed" "Green" }
if ($doSysmon)   { Write-Color "  [OK] Sysmon + Active Response installed" "Green" }
Write-Color "  [INFO] TIDAK ada local user yang dibuat" "Cyan"
Write-Color "" "Cyan"
Write-Color "  Dashboard: https://wazuh-dashboard.lab.example/" "Gray"
Write-Color "============================================" "Cyan"
Write-Host ""
Read-Host "Tekan Enter untuk keluar"
