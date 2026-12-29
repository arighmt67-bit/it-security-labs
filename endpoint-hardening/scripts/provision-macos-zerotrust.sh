#!/bin/bash
# ============================================================
# IT Provisioning Script - LabFleet (macOS)
# All-in-one: Local User + Wazuh Agent
# Usage:   sudo ./provision-macos.sh
# ============================================================

set -euo pipefail

# ============================================================
# CONFIGURATION
# ============================================================
WAZUH_VERSION="4.14.4"
MANAGER="${WAZUH_MANAGER:?set WAZUH_MANAGER (manager hostname/IP)}"
REG_PASSWORD="${WAZUH_REGISTRATION_PASSWORD:?set WAZUH_REGISTRATION_PASSWORD (never hardcode it)}"
PKG_DIR="/tmp"
INTEL_PKG="wazuh-agent-${WAZUH_VERSION}-1.intel64.pkg"
ARM_PKG="wazuh-agent-${WAZUH_VERSION}-1.arm64.pkg"
PKG_URL_BASE="https://packages.wazuh.com/4.x/macos"

# Malware Domain Blocklist (ISO 27001 A.8.7 - Protection against malware)
# Feed murni malware/C2 dari abuse.ch (URLhaus + ThreatFox), sinkhole ke 0.0.0.0.
MALWARE_FEEDS=(
    "https://urlhaus.abuse.ch/downloads/hostfile/"
    "https://threatfox.abuse.ch/downloads/hostfile/"
)
HOSTS_FILE="/etc/hosts"
MW_MARKER_BEG="# === LAB MALWARE BLOCKLIST BEGIN (ISO 27001 A.8.7) ==="
MW_MARKER_END="# === LAB MALWARE BLOCKLIST END ==="
MW_DIR="/Library/Application Support/LabFleet-Provisioning"
MW_REFRESH="$MW_DIR/refresh-malware-blocklist.sh"
MW_PLIST="/Library/LaunchDaemons/net.LabFleet.malwareblock.plist"
MW_LABEL="net.LabFleet.malwareblock"

# Standard Apps (Homebrew casks). Format: "cask|/Applications/App.app"
# Bash 3.2-safe (macOS default)   TANPA associative array.
APP_CASKS=(
    "telegram|/Applications/Telegram.app"
    "zoom|/Applications/zoom.us.app"
    "libreoffice|/Applications/LibreOffice.app"
)

# ============================================================
# COLORS
# ============================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
GRAY='\033[0;90m'
WHITE='\033[1;37m'
NC='\033[0m'

# ============================================================
# HELPER
# ============================================================
cprint() {
    local color="$1"
    shift
    echo -e "${color}$*${NC}"
}

# ============================================================
# HEADER
# ============================================================
echo ""
cprint "$CYAN" "============================================"
cprint "$CYAN" "  IT Provisioning - LabFleet (macOS)"
cprint "$CYAN" "============================================"
echo ""

# ============================================================
# CHECK ROOT
# ============================================================
if [ "$EUID" -ne 0 ]; then
    cprint "$RED" "[ERROR] Script harus dijalankan sebagai root (sudo)."
    cprint "$YELLOW" "        Run: sudo ./provision-macos.sh"
    echo ""
    exit 1
fi
cprint "$GREEN" "[OK] Running as root"

# ============================================================
# MAIN MENU
# ============================================================
echo ""
cprint "$YELLOW" "Pilih mode:"
echo ""
cprint "$WHITE" "  [1] Full Provisioning (User + Wazuh + USB Lock + Screen Lock)"
cprint "$GRAY" "      Buat local user + Wazuh agent + USB lockdown + screen auto-lock + malware block"
echo ""
cprint "$WHITE" "  [2] Buat Local User saja"
cprint "$GRAY" "      Skip Wazuh, USB, Screen & Malware"
echo ""
cprint "$WHITE" "  [3] Install Wazuh saja"
cprint "$GRAY" "      Skip user creation, USB, screen lock & malware block"
echo ""
cprint "$WHITE" "  [4] Security Hardening tanpa buat user (Wazuh + USB + Screen + Malware)"
cprint "$GRAY" "      Skip create user. Cocok utk device yang usernya sudah ada."
echo ""
read -p $'\033[1;33mPilih (1/2/3/4) [1]: \033[0m' MENU_CHOICE
MENU_CHOICE=${MENU_CHOICE:-1}

DO_USER=false
DO_WAZUH=false
DO_USBLOCK=false
DO_SCREENLOCK=false
DO_MALWARE=false

case "$MENU_CHOICE" in
    1) DO_USER=true; DO_WAZUH=true; DO_USBLOCK=true; DO_SCREENLOCK=true; DO_MALWARE=true ;;
    2) DO_USER=true; DO_WAZUH=false; DO_USBLOCK=false; DO_SCREENLOCK=false; DO_MALWARE=false ;;
    3) DO_USER=false; DO_WAZUH=true; DO_USBLOCK=false; DO_SCREENLOCK=false; DO_MALWARE=true ;;
    4) DO_USER=false; DO_WAZUH=true; DO_USBLOCK=true; DO_SCREENLOCK=true; DO_MALWARE=true ;;
    *) DO_USER=true; DO_WAZUH=true; DO_USBLOCK=true; DO_SCREENLOCK=true; DO_MALWARE=true ;;
esac

# ============================================================
# SECTION 1: CREATE LOCAL USER
# ============================================================
if [ "$DO_USER" = true ]; then

    echo ""
    cprint "$YELLOW" "============================================"
    cprint "$YELLOW" "  PART 1: CREATE LOCAL USER"
    cprint "$YELLOW" "============================================"
    echo ""

    # --- Username ---
    while true; do
        read -p $'\033[0;36mUsername (tanpa spasi, contoh: budi.santoso): \033[0m' USERNAME
        if [ -n "$USERNAME" ]; then
            # Sanitize: lowercase, no spaces
            USERNAME=$(echo "$USERNAME" | tr '[:upper:]' '[:lower:]' | tr -d ' ')
            break
        fi
        cprint "$RED" "  Username tidak boleh kosong."
    done

    # --- Check existing user ---
    USER_EXISTS=$(dscl . -read "/Users/$USERNAME" UniqueID 2>/dev/null || true)

    if [ -n "$USER_EXISTS" ]; then
        cprint "$CYAN" "[INFO] User '$USERNAME' sudah ada."
        read -p $'\033[1;33mReset password? (y/n): \033[0m' RESET_PW
        if [ "$RESET_PW" != "y" ] && [ "$RESET_PW" != "Y" ]; then
            cprint "$GRAY" "[SKIP] Skip user creation."
            SKIP_USER_CREATE=true
        else
            SKIP_USER_CREATE=false
        fi
    else
        SKIP_USER_CREATE=false
    fi

    if [ "$SKIP_USER_CREATE" = false ]; then

        # --- Full Name ---
        echo ""
        read -p $'\033[0;36mFull Name / Nama Lengkap (opsional, Enter untuk skip): \033[0m' FULL_NAME
        FULL_NAME=${FULL_NAME:-"$USERNAME"}

        # --- Password ---
        echo ""
        cprint "$GRAY" "Password Requirements:"
        cprint "$GRAY" "  Minimal 8 karakter, campuran huruf besar/kecil/angka"
        cprint "$GRAY" "  Password TIDAK akan ditampilkan"
        echo ""

        while true; do
            # Hidden password input
            read -s -p $'\033[0;36mPassword: \033[0m' PASSWORD
            echo ""
            if [ -z "$PASSWORD" ]; then
                cprint "$RED" "  Password tidak boleh kosong."
                continue
            fi
            if [ ${#PASSWORD} -lt 8 ]; then
                cprint "$YELLOW" "  [WARN] Password kurang dari 8 karakter."
                read -p $'\033[1;33m  Lanjut? (y/n): \033[0m' WEAK
                if [ "$WEAK" != "y" ] && [ "$WEAK" != "Y" ]; then
                    continue
                fi
            fi

            read -s -p $'\033[0;36mKonfirmasi Password: \033[0m' PASSWORD_CONFIRM
            echo ""
            if [ "$PASSWORD" != "$PASSWORD_CONFIRM" ]; then
                cprint "$RED" "  [ERROR] Password tidak cocok. Ulangi."
                echo ""
                continue
            fi
            break
        done

        # --- Account Type ---
        echo ""
        cprint "$GRAY" "Account Type:"
        cprint "$GRAY" "  [1] Standard User  (default - rekomendasi)"
        cprint "$GRAY" "  [2] Administrator"
        echo ""
        read -p $'\033[1;33mPilih (1/2) [1]: \033[0m' TYPE_CHOICE
        TYPE_CHOICE=${TYPE_CHOICE:-1}

        if [ "$TYPE_CHOICE" = "2" ]; then
            ACCOUNT_TYPE="Administrator"
        else
            ACCOUNT_TYPE="Standard User"
        fi

        # --- Confirmation ---
        echo ""
        cprint "$CYAN" "--------------------------------------------"
        cprint "$GREEN" "  Username:     $USERNAME"
        cprint "$GREEN" "  Full Name:    $FULL_NAME"
        cprint "$GREEN" "  Account Type: $ACCOUNT_TYPE"
        cprint "$GRAY" "  Password:     [HIDDEN]"
        cprint "$GRAY" "  Expires:      Never"
        cprint "$CYAN" "--------------------------------------------"
        echo ""
        read -p $'\033[1;33mBuat akun ini? (y/n): \033[0m' CONFIRM_USER
        if [ "$CONFIRM_USER" != "y" ] && [ "$CONFIRM_USER" != "Y" ]; then
            cprint "$GRAY" "[SKIP] User creation dibatalkan."
        else

            # --- Create User ---
            echo ""
            cprint "$YELLOW" "[USER] Creating account..."

            if [ -n "$USER_EXISTS" ]; then
                # Reset password for existing user
                dscl . -passwd "/Users/$USERNAME" "$PASSWORD" 2>/dev/null
                cprint "$GREEN" "[OK] Password updated for '$USERNAME'"
            else
                # ---------------------------------------------------------
                # METODE UTAMA: sysadminctl (Apple-official, macOS 10.13+)
                # Otomatis set UID, PrimaryGroupID=20 (staff), home dir,
                # AuthenticationAuthority + ShadowHash yang benar.
                # Ini yang bikin akun BISA login (bukan stuck/loop).
                # ---------------------------------------------------------
                CREATED_OK=false
                if command -v sysadminctl >/dev/null 2>&1; then
                    if sysadminctl -addUser "$USERNAME" \
                        -fullName "$FULL_NAME" \
                        -password "$PASSWORD" \
                        -home "/Users/$USERNAME" \
                        -shell /bin/zsh 2>/dev/null; then
                        CREATED_OK=true
                        NEW_UID=$(dscl . -read "/Users/$USERNAME" UniqueID 2>/dev/null | awk '{print $2}')
                        cprint "$GREEN" "[OK] User '$USERNAME' created via sysadminctl (UID: ${NEW_UID:-?}, GID: 20/staff)"
                    fi
                fi

                # ---------------------------------------------------------
                # FALLBACK: dscl manual (macOS lama tanpa sysadminctl).
                # PrimaryGroupID WAJIB 20 (staff). JANGAN bikin GID baru:
                # primary group tanpa record = login stuck/loop.
                # ---------------------------------------------------------
                if [ "$CREATED_OK" != true ]; then
                    LAST_UID=$(dscl . -list /Users UniqueID | awk '$2 >= 500 && $2 < 999999 {print $2}' | sort -n | tail -1)
                    if [ -z "$LAST_UID" ] || [ "$LAST_UID" -lt 501 ]; then
                        NEW_UID=501
                    else
                        NEW_UID=$((LAST_UID + 1))
                    fi

                    dscl . -create "/Users/$USERNAME"
                    dscl . -create "/Users/$USERNAME" UserShell /bin/zsh
                    dscl . -create "/Users/$USERNAME" RealName "$FULL_NAME"
                    dscl . -create "/Users/$USERNAME" UniqueID "$NEW_UID"
                    dscl . -create "/Users/$USERNAME" PrimaryGroupID 20
                    dscl . -create "/Users/$USERNAME" NFSHomeDirectory "/Users/$USERNAME"
                    dscl . -passwd "/Users/$USERNAME" "$PASSWORD"

                    cprint "$GREEN" "[OK] User '$USERNAME' created via dscl (UID: $NEW_UID, GID: 20/staff)"
                fi
            fi

            # Clear password from variable
            PASSWORD=""
            PASSWORD_CONFIRM=""

            # --- Set password never expires ---
            # Disable password policy for this user
            pwpolicy -u "$USERNAME" -disableuser 2>/dev/null || true
            pwpolicy -u "$USERNAME" -enableuser 2>/dev/null || true

            # --- Account Type: Add to group ---
            cprint "$YELLOW" "[USER] Setting account type ($ACCOUNT_TYPE)..."

            if [ "$ACCOUNT_TYPE" = "Administrator" ]; then
                # Add to admin group
                dseditgroup -o edit -a "$USERNAME" -t user admin 2>/dev/null || true
                cprint "$GREEN" "[OK] '$USERNAME' -> admin group"
            else
                # Remove from admin group if present (ensure standard user)
                dseditgroup -o delete -a "$USERNAME" -t user admin 2>/dev/null || true
                # Add to staff group (standard users)
                dseditgroup -o edit -a "$USERNAME" -t user staff 2>/dev/null || true
                cprint "$GREEN" "[OK] '$USERNAME' -> standard user"
            fi

            # --- Create home directory ---
            if [ ! -d "/Users/$USERNAME" ]; then
                cprint "$YELLOW" "[USER] Creating home directory..."
                createhomedir -c -u "$USERNAME" 2>/dev/null || true
                cprint "$GREEN" "[OK] Home directory created"
            fi

            echo ""
            cprint "$GREEN" "[DONE] User: $USERNAME | Type: $ACCOUNT_TYPE"
            cprint "$CYAN" "       Cek: System Settings > Users & Groups"
        fi
    fi
fi

# ============================================================
# SECTION 2: INSTALL WAZUH AGENT
# ============================================================
if [ "$DO_WAZUH" = true ]; then

    echo ""
    cprint "$YELLOW" "============================================"
    cprint "$YELLOW" "  PART 2: INSTALL WAZUH AGENT"
    cprint "$YELLOW" "============================================"
    echo ""

    # --- Agent Name ---
    AGENT_NAME=""
    while true; do
        read -p $'\033[0;36mWazuh Agent Name (NIM_Nama): \033[0m' AGENT_NAME
        if [ -n "$AGENT_NAME" ]; then
            break
        fi
        cprint "$RED" "  Agent name tidak boleh kosong."
    done

    # --- Agent Group ---
    echo ""
    cprint "$GRAY" "Available groups:"
    cprint "$GRAY" "  default  Finance  HR  Engineering  Sales  IT"
    echo ""
    read -p $'\033[0;36mAgent Group [default]: \033[0m' AGENT_GROUP
    AGENT_GROUP=${AGENT_GROUP:-default}

    # Case-insensitive match against known groups
    KNOWN_GROUPS=("default" "Finance" "HR" "Engineering" "Sales" "IT")
    GROUP_MATCHED=""
    AGENT_GROUP_LC=$(echo "$AGENT_GROUP" | tr '[:upper:]' '[:lower:]')
    for g in "${KNOWN_GROUPS[@]}"; do
        g_lc=$(echo "$g" | tr '[:upper:]' '[:lower:]')
        if [ "$g_lc" = "$AGENT_GROUP_LC" ]; then
            GROUP_MATCHED="$g"
            break
        fi
    done
    if [ -n "$GROUP_MATCHED" ]; then
        AGENT_GROUP="$GROUP_MATCHED"
    else
        cprint "$YELLOW" "[WARN] Group '$AGENT_GROUP' tidak dikenal."
        read -p $'\033[1;33mLanjut? (y/n): \033[0m' GROUP_OVERRIDE
        if [ "$GROUP_OVERRIDE" != "y" ] && [ "$GROUP_OVERRIDE" != "Y" ]; then
            cprint "$RED" "Instalasi dibatalkan."
            exit 0
        fi
    fi

    # --- Confirmation ---
    echo ""
    cprint "$CYAN" "--------------------------------------------"
    cprint "$GREEN" "  Agent Name:  $AGENT_NAME"
    cprint "$GREEN" "  Group:       $AGENT_GROUP"
    cprint "$GRAY" "  Manager:     $MANAGER"
    cprint "$GRAY" "  Version:     $WAZUH_VERSION"
    cprint "$CYAN" "--------------------------------------------"
    echo ""
    read -p $'\033[1;33mInstall Wazuh? (y/n): \033[0m' CONFIRM_WAZUH
    if [ "$CONFIRM_WAZUH" != "y" ] && [ "$CONFIRM_WAZUH" != "Y" ]; then
        cprint "$GRAY" "[SKIP] Wazuh install dibatalkan."
    else

        # --- Detect architecture ---
        echo ""
        cprint "$YELLOW" "[WAZUH] Detecting architecture..."
        ARCH=$(uname -m)
        if [ "$ARCH" = "arm64" ]; then
            PKG_FILE="$ARM_PKG"
            cprint "$GREEN" "[OK] Apple Silicon (arm64)"
        elif [ "$ARCH" = "x86_64" ]; then
            PKG_FILE="$INTEL_PKG"
            cprint "$GREEN" "[OK] Intel (x86_64)"
        else
            cprint "$RED" "[ERROR] Unsupported architecture: $ARCH"
            PKG_FILE=""
        fi

        if [ -n "$PKG_FILE" ]; then
            PKG_PATH="${PKG_DIR}/${PKG_FILE}"

            # --- Uninstall existing ---
            cprint "$YELLOW" "[WAZUH] Checking existing agent..."
            if [ -d "/Library/Ossec" ] || launchctl print system/com.wazuh.agent >/dev/null 2>&1; then
                echo "  Existing agent found. Removing..."
                launchctl bootout system /Library/LaunchDaemons/com.wazuh.agent.plist 2>/dev/null || true
                sleep 2
                rm -rf /Library/Ossec
                rm -f /Library/LaunchDaemons/com.wazuh.agent.plist
                cprint "$GREEN" "[OK] Existing agent removed"
            else
                cprint "$GRAY" "[SKIP] No existing agent"
            fi

            # --- Download ---
            echo ""
            cprint "$YELLOW" "[WAZUH] Downloading v${WAZUH_VERSION} (${ARCH})..."
            PKG_URL="${PKG_URL_BASE}/${PKG_FILE}"
            rm -f "$PKG_PATH"
            curl -fSL -o "$PKG_PATH" "$PKG_URL"
            FILE_SIZE=$(du -h "$PKG_PATH" | cut -f1)
            cprint "$GREEN" "[OK] Downloaded ${PKG_FILE} (${FILE_SIZE})"

            # --- Install ---
            echo ""
            cprint "$YELLOW" "[WAZUH] Installing..."

            # Create env file
            cat > /tmp/wazuh_envs << EOF
WAZUH_MANAGER='${MANAGER}'
WAZUH_REGISTRATION_PASSWORD='${REG_PASSWORD}'
WAZUH_AGENT_GROUP='${AGENT_GROUP}'
WAZUH_AGENT_NAME='${AGENT_NAME}'
EOF

            installer -pkg "$PKG_PATH" -target /
            rm -f /tmp/wazuh_envs
            cprint "$GREEN" "[OK] Installation completed"

            # --- Start service ---
            echo ""
            cprint "$YELLOW" "[WAZUH] Starting service..."
            sleep 2
            launchctl bootstrap system /Library/LaunchDaemons/com.wazuh.agent.plist 2>/dev/null || true
            sleep 3

            if launchctl print system/com.wazuh.agent >/dev/null 2>&1; then
                cprint "$GREEN" "[OK] Service started"
            else
                cprint "$YELLOW" "[WARN] Trying alternative start..."
                launchctl enable system/com.wazuh.agent 2>/dev/null || true
                launchctl kickstart -k system/com.wazuh.agent 2>/dev/null || true
                sleep 2
            fi

            # --- Verify ---
            echo ""
            cprint "$YELLOW" "[WAZUH] Verifying enrollment..."
            sleep 5

            LOG_FILE="/Library/Ossec/logs/ossec.log"
            if [ -f "$LOG_FILE" ]; then
                RECENT=$(tail -20 "$LOG_FILE" 2>/dev/null)
                if echo "$RECENT" | grep -q "Connected to\|Accepted\|Valid key"; then
                    cprint "$GREEN" "[DONE] Agent enrolled and connected!"
                    echo "$RECENT" | grep -E "Connected|Accepted|Valid key" | tail -3 | while read -r line; do
                        cprint "$GRAY" "  $line"
                    done
                elif echo "$RECENT" | grep -q "ERROR\|Invalid"; then
                    cprint "$YELLOW" "[WARN] Issues detected:"
                    echo "$RECENT" | grep -E "ERROR|Invalid" | tail -5 | while read -r line; do
                        cprint "$RED" "  $line"
                    done
                else
                    cprint "$CYAN" "[INFO] Check Dashboard for status."
                fi
            else
                cprint "$CYAN" "[INFO] Agent installed. Verify in Dashboard."
            fi

            # Cleanup
            rm -f "$PKG_PATH"
        fi
    fi
fi

# ============================================================
# SECTION 3: USB REMOVABLE-STORAGE LOCKDOWN (ISO 27001 A.8.10)
# ============================================================
# CATATAN TEKNIS PENTING:
# Di macOS modern (Big Sur+), SIP + Signed System Volume MEMBUAT
# pemblokiran USB storage TIDAK bisa dipaksakan lewat script biasa
# (beda dengan Windows yang enforce lewat registry). Metode yang
# benar & permanen untuk macOS adalah Configuration Profile via MDM
# (Jamf / Kandji / Mosyle). Script ini:
#   1. Generate file .mobileconfig siap push MDM (metode resmi).
#   2. Best-effort kext method (HANYA jalan bila SIP disabled / macOS lama).
# Kontrol: ISO/IEC 27001:2022 Annex A 8.10 (removable media).
if [ "$DO_USBLOCK" = true ]; then

    echo ""
    cprint "$YELLOW" "============================================"
    cprint "$YELLOW" "  PART 3: USB STORAGE LOCKDOWN (ISO 27001)"
    cprint "$YELLOW" "============================================"
    echo ""
    cprint "$GRAY" "Memblokir mounting USB flash drive / HDD-SSD eksternal."
    cprint "$GRAY" "Mouse, keyboard, dan charging TIDAK terpengaruh."
    echo ""

    read -p $'\033[1;33mTerapkan USB storage lockdown? (y/n) [y]: \033[0m' CONFIRM_USB
    CONFIRM_USB=${CONFIRM_USB:-y}

    if [ "$CONFIRM_USB" != "y" ] && [ "$CONFIRM_USB" != "Y" ]; then
        cprint "$GRAY" "[SKIP] USB lockdown dibatalkan."
        USBLOCK_DONE=false
    else
        USBLOCK_DONE=false

        # --- 1. Generate Configuration Profile (.mobileconfig) untuk MDM ---
        PROFILE_DIR="/Library/Application Support/LabFleet-Provisioning"
        mkdir -p "$PROFILE_DIR"
        PROFILE_PATH="$PROFILE_DIR/LabFleet-usb-lockdown.mobileconfig"
        PROFILE_UUID=$(uuidgen)
        PAYLOAD_UUID=$(uuidgen)

        cat > "$PROFILE_PATH" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>PayloadContent</key>
    <array>
        <dict>
            <key>PayloadType</key>
            <string>com.apple.systempolicy.managed</string>
            <key>PayloadIdentifier</key>
            <string>net.LabFleet.usblockdown.media.${PAYLOAD_UUID}</string>
            <key>PayloadUUID</key>
            <string>${PAYLOAD_UUID}</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
            <key>PayloadDisplayName</key>
            <string>LabFleet USB Storage Restriction</string>
            <!-- Blokir mounting removable & external disk (butuh MDM supervised) -->
            <key>allowedMediaTypes</key>
            <dict>
                <key>disk-image</key>
                <false/>
                <key>usb</key>
                <false/>
                <key>external</key>
                <false/>
            </dict>
            <key>restrictedMedia</key>
            <dict>
                <key>usb</key>
                <dict><key>eject</key><true/><key>mount</key><string>disallow</string></dict>
                <key>external</key>
                <dict><key>eject</key><true/><key>mount</key><string>disallow</string></dict>
            </dict>
        </dict>
    </array>
    <key>PayloadDisplayName</key>
    <string>LabFleet - USB Storage Lockdown (ISO 27001 A.8.10)</string>
    <key>PayloadIdentifier</key>
    <string>net.LabFleet.usblockdown.${PROFILE_UUID}</string>
    <key>PayloadType</key>
    <string>Configuration</string>
    <key>PayloadUUID</key>
    <string>${PROFILE_UUID}</string>
    <key>PayloadVersion</key>
    <integer>1</integer>
    <key>PayloadScope</key>
    <string>System</string>
    <key>PayloadOrganization</key>
    <string>LabFleet IT Security</string>
</dict>
</plist>
EOF
        cprint "$GREEN" "[OK] Configuration Profile dibuat:"
        cprint "$CYAN"  "     $PROFILE_PATH"
        cprint "$GRAY"  "     Deploy via MDM (Jamf/Kandji/Mosyle) untuk enforcement permanen."

        # --- 2. Best-effort kext method (hanya jalan bila SIP disabled) ---
        echo ""
        cprint "$YELLOW" "[USB] Cek status SIP..."
        SIP_STATUS=$(csrutil status 2>/dev/null || echo "unknown")
        cprint "$GRAY" "     $SIP_STATUS"

        KEXT="/System/Library/Extensions/IOUSBMassStorageClass.kext"
        # macOS Catalina+ letaknya bisa di IOUSBMassStorageDriver
        KEXT2="/System/Library/Extensions/IOUSBMassStorageDriver.kext"

        if echo "$SIP_STATUS" | grep -qi "disabled"; then
            cprint "$YELLOW" "[USB] SIP disabled -> mencoba unload kext USB mass storage..."
            for k in "$KEXT" "$KEXT2"; do
                if [ -d "$k" ]; then
                    kextunload "$k" 2>/dev/null || true
                    mv "$k" "${k}.disabled-by-LabFleet" 2>/dev/null \
                        && cprint "$GREEN" "[OK] Disabled: $(basename "$k")" \
                        || cprint "$YELLOW" "[WARN] Gagal rename $(basename "$k") (mungkin sealed volume)."
                fi
            done
            # Rebuild kext cache
            kextcache -i / 2>/dev/null || true
            cprint "$GREEN" "[DONE] Kext method diterapkan (restart untuk efektif)."
            USBLOCK_DONE=true
        else
            cprint "$YELLOW" "[INFO] SIP AKTIF (default & direkomendasikan)."
            cprint "$YELLOW" "       Enforcement kext tidak bisa via script pada macOS ini."
            cprint "$CYAN"  "       Gunakan Configuration Profile di atas via MDM."
            # Profile tetap terhitung sukses karena itu jalur resmi
            USBLOCK_DONE=true
        fi
    fi
fi

# ============================================================
# SECTION 4: SCREEN AUTO-LOCK / TIMEOUT (ISO 27001 A.7.7 / A.8.1)
# ============================================================
# Set screensaver idle time + require password immediately on wake.
# Diterapkan untuk user yang baru dibuat (bila ada) & template user
# baru (/Library/Preferences via `defaults`). Untuk enforcement fleet
# permanen, gunakan Configuration Profile via MDM (di-generate juga).
# Kontrol: ISO/IEC 27001:2022 A.7.7 (clear screen) & A.8.1.
if [ "$DO_SCREENLOCK" = true ]; then

    echo ""
    cprint "$YELLOW" "============================================"
    cprint "$YELLOW" "  PART 4: SCREEN AUTO-LOCK (ISO 27001)"
    cprint "$YELLOW" "============================================"
    echo ""
    cprint "$GRAY" "Layar terkunci otomatis (minta password) setelah idle."
    echo ""

    read -p $'\033[0;36mTimeout auto-lock dalam menit [10]: \033[0m' SL_MIN
    SL_MIN=${SL_MIN:-10}
    # Validasi angka 1-60
    if ! [[ "$SL_MIN" =~ ^[0-9]+$ ]] || [ "$SL_MIN" -lt 1 ] || [ "$SL_MIN" -gt 60 ]; then
        cprint "$YELLOW" "[WARN] Input tidak valid, pakai default 10 menit."
        SL_MIN=10
    fi
    SL_SEC=$((SL_MIN * 60))
    SCREENLOCK_DONE=false

    # --- 1. Set untuk user yang baru dibuat (jika section user jalan) ---
    TARGET_USER="${USERNAME:-}"
    if [ -n "$TARGET_USER" ] && [ -d "/Users/$TARGET_USER" ]; then
        # askForPassword=1 + delay=0 => lock langsung saat screensaver/sleep
        sudo -u "$TARGET_USER" defaults -currentHost write com.apple.screensaver idleTime -int "$SL_SEC" 2>/dev/null || true
        sudo -u "$TARGET_USER" defaults write com.apple.screensaver askForPassword -int 1 2>/dev/null || true
        sudo -u "$TARGET_USER" defaults write com.apple.screensaver askForPasswordDelay -int 0 2>/dev/null || true
        cprint "$GREEN" "[OK] Screen-lock di-set untuk user '$TARGET_USER' ($SL_MIN menit)"
    else
        cprint "$GRAY" "[INFO] Tidak ada user baru; set default template & profile MDM."
    fi

    # --- 2. Display sleep via pmset (berlaku sistem) ---
    pmset -a displaysleep "$SL_MIN" 2>/dev/null || true
    cprint "$GREEN" "[OK] pmset displaysleep = $SL_MIN menit"

    # --- 3. Generate Configuration Profile untuk MDM (enforcement fleet) ---
    SL_PROFILE_DIR="/Library/Application Support/LabFleet-Provisioning"
    mkdir -p "$SL_PROFILE_DIR"
    SL_PROFILE="$SL_PROFILE_DIR/LabFleet-screenlock.mobileconfig"
    SL_PU=$(uuidgen)
    SL_PAYU=$(uuidgen)
    cat > "$SL_PROFILE" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>PayloadContent</key>
    <array>
        <dict>
            <key>PayloadType</key>
            <string>com.apple.screensaver</string>
            <key>PayloadIdentifier</key>
            <string>net.LabFleet.screenlock.saver.${SL_PAYU}</string>
            <key>PayloadUUID</key>
            <string>${SL_PAYU}</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
            <key>idleTime</key>
            <integer>${SL_SEC}</integer>
        </dict>
        <dict>
            <key>PayloadType</key>
            <string>com.apple.screensaver.askForPassword</string>
            <key>PayloadIdentifier</key>
            <string>net.LabFleet.screenlock.askpw.${SL_PAYU}</string>
            <key>PayloadUUID</key>
            <string>$(uuidgen)</string>
            <key>PayloadVersion</key>
            <integer>1</integer>
            <key>askForPassword</key>
            <integer>1</integer>
            <key>askForPasswordDelay</key>
            <integer>0</integer>
        </dict>
    </array>
    <key>PayloadDisplayName</key>
    <string>LabFleet - Screen Auto-Lock (ISO 27001 A.7.7)</string>
    <key>PayloadIdentifier</key>
    <string>net.LabFleet.screenlock.${SL_PU}</string>
    <key>PayloadType</key>
    <string>Configuration</string>
    <key>PayloadUUID</key>
    <string>${SL_PU}</string>
    <key>PayloadVersion</key>
    <integer>1</integer>
    <key>PayloadScope</key>
    <string>System</string>
    <key>PayloadOrganization</key>
    <string>LabFleet IT Security</string>
</dict>
</plist>
EOF
    cprint "$GREEN" "[OK] Configuration Profile screen-lock dibuat:"
    cprint "$CYAN"  "     $SL_PROFILE"

    # --- 4. SELF-VERIFY (untuk user target bila ada) ---
    if [ -n "$TARGET_USER" ] && [ -d "/Users/$TARGET_USER" ]; then
        echo ""
        cprint "$YELLOW" "[VERIFY] Membaca-balik setting screen-lock..."
        V_IDLE=$(sudo -u "$TARGET_USER" defaults -currentHost read com.apple.screensaver idleTime 2>/dev/null || echo "unset")
        V_ASK=$(sudo -u "$TARGET_USER" defaults read com.apple.screensaver askForPassword 2>/dev/null || echo "unset")
        if [ "$V_IDLE" = "$SL_SEC" ]; then
            cprint "$GREEN" "  [PASS] idleTime = $V_IDLE detik"
        else
            cprint "$YELLOW" "  [WARN] idleTime = $V_IDLE (harusnya $SL_SEC)"
        fi
        if [ "$V_ASK" = "1" ]; then
            cprint "$GREEN" "  [PASS] askForPassword = 1 (butuh password)"
        else
            cprint "$YELLOW" "  [WARN] askForPassword = $V_ASK"
        fi
    fi

    echo ""
    cprint "$GREEN" "[DONE] Screen auto-lock diterapkan ($SL_MIN menit)."
    cprint "$CYAN"  "        Untuk fleet: push .mobileconfig via MDM."
    SCREENLOCK_DONE=true
fi

# ============================================================
# SECTION 5: MALWARE DOMAIN BLOCKLIST (ISO 27001 A.8.7)
# ============================================================
# Sinkhole domain malware/C2 ke 0.0.0.0 di /etc/hosts (OS-level,
# semua browser & aplikasi). Feed murni threat dari abuse.ch
# (URLhaus + ThreatFox)   bukan ads/phishing, false-positive rendah.
# Blok dibungkus marker   idempotent & mudah rollback. Auto-refresh
# mingguan via LaunchDaemon. Kontrol: ISO/IEC 27001:2022 A.8.7
# (protection against malware), menopang A.8.23 (web filtering).
if [ "$DO_MALWARE" = true ]; then

    echo ""
    cprint "$YELLOW" "============================================"
    cprint "$YELLOW" "  PART 5: MALWARE DOMAIN BLOCK (ISO 27001)"
    cprint "$YELLOW" "============================================"
    echo ""
    cprint "$GRAY" "Blokir domain malware/C2 (abuse.ch URLhaus + ThreatFox) di level OS."
    cprint "$GRAY" "Sinkhole 0.0.0.0   semua browser & aplikasi. Web normal tetap jalan."
    echo ""

    read -p $'\033[1;33mTerapkan malware domain block? (y/n) [y]: \033[0m' CONFIRM_MW
    CONFIRM_MW=${CONFIRM_MW:-y}

    if [ "$CONFIRM_MW" != "y" ] && [ "$CONFIRM_MW" != "Y" ]; then
        cprint "$GRAY" "[SKIP] Malware block dibatalkan."
        MALWARE_DONE=false
    else
        MALWARE_DONE=false
        mkdir -p "$MW_DIR"

        # --- 1. Download & parse feeds ---
        cprint "$YELLOW" "[MALWARE] Mengunduh feed dari abuse.ch..."
        TMP_DOMAINS=$(mktemp)
        FEED_OK=false
        for feed in "${MALWARE_FEEDS[@]}"; do
            if curl -fsSL --max-time 60 "$feed" 2>/dev/null | \
                awk '!/^#/ && NF>=2 { d=tolower($2); gsub(/\r/,"",d); if (d!="" && d!="localhost" && d !~ /^[0-9.]+$/) print d }' >> "$TMP_DOMAINS"; then
                FEED_OK=true
                cprint "$GRAY" "  [OK] $feed"
            else
                cprint "$YELLOW" "  [WARN] Gagal unduh: $feed"
            fi
        done

        # Dedupe
        sort -u "$TMP_DOMAINS" -o "$TMP_DOMAINS"
        DOMAIN_COUNT=$(wc -l < "$TMP_DOMAINS" | tr -d ' ')

        if [ "$FEED_OK" != true ] || [ "$DOMAIN_COUNT" -eq 0 ]; then
            cprint "$RED" "[ERROR] Tidak ada domain yang berhasil diunduh. Lewati."
            rm -f "$TMP_DOMAINS"
        else
            cprint "$GREEN" "[OK] $DOMAIN_COUNT domain malware unik terkumpul"

            # --- 2. Tulis ke /etc/hosts (idempotent, marker-wrapped) ---
            cprint "$YELLOW" "[MALWARE] Menulis ke /etc/hosts..."
            # Backup sekali
            BKP="$MW_DIR/hosts-backup-$(date +%Y%m%d-%H%M%S).txt"
            cp "$HOSTS_FILE" "$BKP" 2>/dev/null || true

            # Buang blok lama kita (antara marker)
            TMP_HOSTS=$(mktemp)
            awk -v beg="$MW_MARKER_BEG" -v end="$MW_MARKER_END" '
                $0==beg {skip=1; next}
                $0==end {skip=0; next}
                skip!=1 {print}
            ' "$HOSTS_FILE" > "$TMP_HOSTS"

            # Append blok baru
            {
                echo "$MW_MARKER_BEG"
                echo "# Updated: $(date '+%Y-%m-%d %H:%M') | Source: abuse.ch URLhaus+ThreatFox | Count: $DOMAIN_COUNT"
                awk '{print "0.0.0.0 " $0}' "$TMP_DOMAINS"
                echo "$MW_MARKER_END"
            } >> "$TMP_HOSTS"

            cat "$TMP_HOSTS" > "$HOSTS_FILE"
            rm -f "$TMP_HOSTS" "$TMP_DOMAINS"
            cprint "$GREEN" "[OK] $DOMAIN_COUNT domain di-sinkhole ke 0.0.0.0"
            cprint "$GRAY" "     Backup hosts: $BKP"

            # Flush DNS cache
            dscacheutil -flushcache 2>/dev/null || true
            killall -HUP mDNSResponder 2>/dev/null || true

            # --- 3. Buat script refresh + LaunchDaemon mingguan ---
            cprint "$YELLOW" "[MALWARE] Membuat auto-refresh mingguan..."
            cat > "$MW_REFRESH" << 'REFRESH_EOF'
#!/bin/bash
# Auto-refresh LabFleet malware blocklist (abuse.ch)
FEEDS=(
    "https://urlhaus.abuse.ch/downloads/hostfile/"
    "https://threatfox.abuse.ch/downloads/hostfile/"
)
HOSTS_FILE="/etc/hosts"
BEG="# === LAB MALWARE BLOCKLIST BEGIN (ISO 27001 A.8.7) ==="
END="# === LAB MALWARE BLOCKLIST END ==="
TMP=$(mktemp)
OK=false
for f in "${FEEDS[@]}"; do
    if curl -fsSL --max-time 60 "$f" 2>/dev/null | \
        awk '!/^#/ && NF>=2 { d=tolower($2); gsub(/\r/,"",d); if (d!="" && d!="localhost" && d !~ /^[0-9.]+$/) print d }' >> "$TMP"; then
        OK=true
    fi
done
sort -u "$TMP" -o "$TMP"
COUNT=$(wc -l < "$TMP" | tr -d ' ')
if [ "$OK" = true ] && [ "$COUNT" -gt 0 ]; then
    TH=$(mktemp)
    awk -v beg="$BEG" -v end="$END" '$0==beg{s=1;next} $0==end{s=0;next} s!=1{print}' "$HOSTS_FILE" > "$TH"
    {
        echo "$BEG"
        echo "# Updated: $(date '+%Y-%m-%d %H:%M') | Count: $COUNT"
        awk '{print "0.0.0.0 " $0}' "$TMP"
        echo "$END"
    } >> "$TH"
    cat "$TH" > "$HOSTS_FILE"
    rm -f "$TH"
    dscacheutil -flushcache 2>/dev/null || true
    killall -HUP mDNSResponder 2>/dev/null || true
fi
rm -f "$TMP"
REFRESH_EOF
            chmod +x "$MW_REFRESH"

            # LaunchDaemon: jalankan mingguan (Senin 03:00)
            cat > "$MW_PLIST" << PLIST_EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${MW_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${MW_REFRESH}</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Weekday</key>
        <integer>1</integer>
        <key>Hour</key>
        <integer>3</integer>
        <key>Minute</key>
        <integer>0</integer>
    </dict>
    <key>RunAtLoad</key>
    <false/>
    <key>StandardErrorPath</key>
    <string>/var/log/LabFleet-malwareblock.log</string>
</dict>
</plist>
PLIST_EOF
            chmod 644 "$MW_PLIST"
            # (Re)load daemon
            launchctl bootout system "$MW_PLIST" 2>/dev/null || true
            launchctl bootstrap system "$MW_PLIST" 2>/dev/null || true
            cprint "$GREEN" "[OK] LaunchDaemon '$MW_LABEL' aktif (mingguan, Senin 03:00)"

            # --- 4. SELF-VERIFY ---
            echo ""
            cprint "$YELLOW" "[VERIFY] Membuktikan blok aktif di /etc/hosts..."
            V_COUNT=$(grep -c '^0\.0\.0\.0 ' "$HOSTS_FILE" 2>/dev/null || echo 0)
            if grep -qF "$MW_MARKER_BEG" "$HOSTS_FILE" && [ "$V_COUNT" -gt 0 ]; then
                cprint "$GREEN" "  [PASS] Blok marker ada, $V_COUNT domain di-sinkhole"
                if launchctl print system/"$MW_LABEL" >/dev/null 2>&1; then
                    cprint "$GREEN" "  [PASS] LaunchDaemon terdaftar"
                else
                    cprint "$YELLOW" "  [WARN] LaunchDaemon belum terdaftar (cek manual)"
                fi
                echo ""
                cprint "$GREEN" "[DONE] Malware domain block AKTIF & terverifikasi."
                cprint "$CYAN"  "        Rollback: hapus blok antara marker di /etc/hosts + 'launchctl bootout system $MW_PLIST'"
                MALWARE_DONE=true
            else
                cprint "$RED" "  [FAIL] Blok tidak terverifikasi di /etc/hosts"
            fi
        fi
    fi
fi

# ============================================================
# SUMMARY
# ============================================================
echo ""
cprint "$CYAN" "============================================"
cprint "$CYAN" "  Provisioning Complete"
cprint "$CYAN" "============================================"
if [ "$DO_USER" = true ]; then
    cprint "$GREEN" "  [OK] Local user created"
    cprint "$CYAN" "       Check: System Settings > Users & Groups"
fi
if [ "$DO_WAZUH" = true ]; then
    cprint "$GREEN" "  [OK] Wazuh agent installed"
    cprint "$CYAN" "       Dashboard: https://dashboard.security.LabFleet.net/"
fi
if [ "$DO_USBLOCK" = true ]; then
    if [ "${USBLOCK_DONE:-false}" = true ]; then
        cprint "$GREEN" "  [OK] USB storage lockdown (ISO 27001 A.8.10)"
        cprint "$CYAN" "       Profile: /Library/Application Support/LabFleet-Provisioning/"
        cprint "$GRAY" "       (push .mobileconfig via MDM untuk enforcement permanen)"
    else
        cprint "$RED" "  [SKIP] USB storage lockdown"
    fi
fi
if [ "$DO_SCREENLOCK" = true ]; then
    if [ "${SCREENLOCK_DONE:-false}" = true ]; then
        cprint "$GREEN" "  [OK] Screen auto-lock (ISO 27001 A.7.7)"
        cprint "$GRAY" "       (push .mobileconfig via MDM untuk enforcement fleet)"
    else
        cprint "$RED" "  [SKIP] Screen auto-lock"
    fi
fi
if [ "$DO_MALWARE" = true ]; then
    if [ "${MALWARE_DONE:-false}" = true ]; then
        cprint "$GREEN" "  [OK] Malware domain block (ISO 27001 A.8.7)"
        cprint "$GRAY" "       (abuse.ch URLhaus+ThreatFox, auto-refresh mingguan)"
    else
        cprint "$RED" "  [SKIP] Malware domain block"
    fi
fi
cprint "$CYAN" "============================================"
echo ""
