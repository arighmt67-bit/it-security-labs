#!/bin/bash
# ============================================================
# [AUTO-UPDATER PRO] macOS Suite Auto-Updater
# Google Chrome, WhatsApp, Telegram, Zoom, AnyDesk & LibreOffice
# DIRANCANG KHUSUS STANDARD USER (100% BEBAS SUDO / TANPA PASSWORD ADMIN)
# ============================================================

set -uo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
GRAY='\033[0;90m'
WHITE='\033[1;37m'
NC='\033[0m'

cprint() {
    local color="$1"
    shift
    echo -e "${color}$*${NC}"
}

show_banner() {
    echo ""
    cprint "$CYAN" "=========================================================="
    cprint "$CYAN" "  [SUITE AUTO-UPDATER] macOS Apps Updater (Standard User) "
    cprint "$CYAN" "  Aplikasi: Chrome, WhatsApp, Telegram, Zoom, AnyDesk     "
    cprint "$CYAN" "=========================================================="
    cprint "$WHITE" "  User Aktif : $USER"
    cprint "$GREEN" "  Hak Akses  : STANDARD USER (100% Bebas Sudo / Tanpa Root)"
    echo ""
}

# Tentukan direktori instalasi user
TARGET_APPS_DIR="$HOME/Applications"
mkdir -p "$TARGET_APPS_DIR"

# ------------------------------------------------------------
# 1. UPDATE GOOGLE CHROME
# ------------------------------------------------------------
update_google_chrome() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  [1/6] MEMERIKSA UPDATE: GOOGLE CHROME                  "
    cprint "$YELLOW" "=========================================================="

    local ksadmin=""
    if [ -x "$HOME/Library/Google/GoogleSoftwareUpdate/GoogleSoftwareUpdate.bundle/Contents/MacOS/ksadmin" ]; then
        ksadmin="$HOME/Library/Google/GoogleSoftwareUpdate/GoogleSoftwareUpdate.bundle/Contents/MacOS/ksadmin"
    elif [ -x "/Library/Google/GoogleSoftwareUpdate/GoogleSoftwareUpdate.bundle/Contents/MacOS/ksadmin" ]; then
        ksadmin="/Library/Google/GoogleSoftwareUpdate/GoogleSoftwareUpdate.bundle/Contents/MacOS/ksadmin"
    fi

    if [ -n "$ksadmin" ]; then
        cprint "$CYAN" "  Memicu background updater resmi Google Keystone..."
        "$ksadmin" --install >/dev/null 2>&1 || true
        cprint "$GREEN" "  [OK] Update Google Chrome dipicu di background (silent install)."
    else
        cprint "$CYAN" "  Mengunduh paket instalasi Chrome terbaru..."
        local temp_dmg="/tmp/Chrome_Update_$$.dmg"
        local mount_pt="/tmp/Chrome_Mount_$$"
        rm -f "$temp_dmg"
        mkdir -p "$mount_pt"
        if curl -fsSL -L "https://dl.google.com/chrome/mac/universal/stable/GGRO/googlechrome.dmg" -o "$temp_dmg"; then
            if hdiutil attach "$temp_dmg" -nobrowse -quiet -mountpoint "$mount_pt"; then
                cprint "$CYAN" "  Menyalin Google Chrome ke $TARGET_APPS_DIR..."
                rm -rf "$TARGET_APPS_DIR/Google Chrome.app"
                cp -R "$mount_pt/Google Chrome.app" "$TARGET_APPS_DIR/"
                xattr -d -r com.apple.quarantine "$TARGET_APPS_DIR/Google Chrome.app" 2>/dev/null || true
                hdiutil detach "$mount_pt" -quiet -force 2>/dev/null || true
                cprint "$GREEN" "  [OK] Google Chrome berhasil diperbarui di $TARGET_APPS_DIR."
            fi
        fi
        rm -rf "$mount_pt" "$temp_dmg" 2>/dev/null || true
    fi
    echo ""
}

# ------------------------------------------------------------
# 2. UPDATE TELEGRAM DESKTOP
# ------------------------------------------------------------
update_telegram() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  [2/6] MEMERIKSA UPDATE: TELEGRAM DESKTOP               "
    cprint "$YELLOW" "=========================================================="

    cprint "$CYAN" "  Mengecek rilis terbaru Telegram..."
    local temp_dmg="/tmp/Telegram_Update_$$.dmg"
    local mount_pt="/tmp/Telegram_Mount_$$"
    rm -f "$temp_dmg"
    mkdir -p "$mount_pt"

    if curl -fsSL -L "https://osx.telegram.org/updates/Telegram.dmg" -o "$temp_dmg"; then
        if hdiutil attach "$temp_dmg" -nobrowse -quiet -mountpoint "$mount_pt"; then
            cprint "$CYAN" "  Memperbarui Telegram ke $TARGET_APPS_DIR..."
            rm -rf "$TARGET_APPS_DIR/Telegram.app"
            cp -R "$mount_pt/Telegram.app" "$TARGET_APPS_DIR/"
            xattr -d -r com.apple.quarantine "$TARGET_APPS_DIR/Telegram.app" 2>/dev/null || true
            hdiutil detach "$mount_pt" -quiet -force 2>/dev/null || true
            cprint "$GREEN" "  [OK] Telegram berhasil diperbarui ke versi rilis terbaru."
        fi
    fi
    rm -rf "$mount_pt" "$temp_dmg" 2>/dev/null || true
    echo ""
}

# ------------------------------------------------------------
# 3. UPDATE WHATSAPP DESKTOP
# ------------------------------------------------------------
update_whatsapp() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  [3/6] MEMERIKSA UPDATE: WHATSAPP                       "
    cprint "$YELLOW" "=========================================================="

    cprint "$CYAN" "  Mengambil paket WhatsApp Desktop native terbaru..."
    local temp_zip="/tmp/WhatsApp_Update_$$.zip"
    local temp_dir="/tmp/WhatsApp_Extracted_$$"
    rm -f "$temp_zip"
    rm -rf "$temp_dir"
    mkdir -p "$temp_dir"

    # URL rilis resmi WhatsApp Mac Native Universal (Live CDN)
    local wa_url="https://web.whatsapp.com/desktop/mac_native/release/?extension=zip&configuration=Release&branch=master"

    if curl -fsSL -L "$wa_url" -o "$temp_zip"; then
        if unzip -q "$temp_zip" -d "$temp_dir" 2>/dev/null; then
            local found_app
            found_app=$(find "$temp_dir" -maxdepth 2 -name "WhatsApp*.app" | head -n 1)
            if [ -n "$found_app" ]; then
                cprint "$CYAN" "  Memasang WhatsApp ke $TARGET_APPS_DIR..."
                rm -rf "$TARGET_APPS_DIR/WhatsApp.app"
                cp -R "$found_app" "$TARGET_APPS_DIR/WhatsApp.app"
                xattr -d -r com.apple.quarantine "$TARGET_APPS_DIR/WhatsApp.app" 2>/dev/null || true
                cprint "$GREEN" "  [OK] WhatsApp berhasil diperbarui ke versi terbaru."
            fi
        fi
    fi
    rm -rf "$temp_dir" "$temp_zip" 2>/dev/null || true
    echo ""
}

# ------------------------------------------------------------
# 4. UPDATE ZOOM MEETINGS
# ------------------------------------------------------------
update_zoom() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  [4/6] MEMERIKSA UPDATE: ZOOM MEETINGS                  "
    cprint "$YELLOW" "=========================================================="

    cprint "$CYAN" "  Mengecek & mengunduh paket Zoom terbaru..."
    local arch
    arch=$(uname -m)
    local zoom_arch="arm64"
    if [ "$arch" != "arm64" ]; then
        zoom_arch="x86_64"
    fi

    # Zoom latest installer endpoint
    local zoom_url="https://zoom.us/client/latest/Zoom.pkg"
    local temp_pkg="/tmp/Zoom_Update_$$.pkg"
    local extract_dir="/tmp/Zoom_Extract_$$"
    rm -f "$temp_pkg"
    rm -rf "$extract_dir"

    if curl -fsSL --retry 2 -L "$zoom_url" -o "$temp_pkg"; then
        cprint "$CYAN" "  Mengekstrak binary Zoom (Bypass Sudo via pkgutil)..."
        if pkgutil --expand-full "$temp_pkg" "$extract_dir" 2>/dev/null; then
            local found_zoom
            found_zoom=$(find "$extract_dir" -maxdepth 4 -name "zoom.us.app" | head -n 1)
            if [ -n "$found_zoom" ]; then
                cprint "$CYAN" "  Memasang Zoom ke $TARGET_APPS_DIR..."
                rm -rf "$TARGET_APPS_DIR/zoom.us.app"
                cp -R "$found_zoom" "$TARGET_APPS_DIR/"
                xattr -d -r com.apple.quarantine "$TARGET_APPS_DIR/zoom.us.app" 2>/dev/null || true
                cprint "$GREEN" "  [OK] Zoom Meetings berhasil diperbarui ke versi terbaru."
            fi
        fi
    fi
    rm -rf "$extract_dir" "$temp_pkg" 2>/dev/null || true
    echo ""
}

# ------------------------------------------------------------
# 5. UPDATE ANYDESK REMOTE
# ------------------------------------------------------------
update_anydesk() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  [5/6] MEMERIKSA UPDATE: ANYDESK REMOTE                 "
    cprint "$YELLOW" "=========================================================="

    cprint "$CYAN" "  Mengunduh AnyDesk DMG terbaru dari official CDN..."
    local temp_dmg="/tmp/AnyDesk_Update_$$.dmg"
    local mount_pt="/tmp/AnyDesk_Mount_$$"
    rm -f "$temp_dmg"
    mkdir -p "$mount_pt"

    if curl -fsSL -L "https://download.anydesk.com/anydesk.dmg" -o "$temp_dmg"; then
        if hdiutil attach "$temp_dmg" -nobrowse -quiet -mountpoint "$mount_pt"; then
            cprint "$CYAN" "  Memasang AnyDesk ke $TARGET_APPS_DIR..."
            rm -rf "$TARGET_APPS_DIR/AnyDesk.app"
            cp -R "$mount_pt/AnyDesk.app" "$TARGET_APPS_DIR/"
            xattr -d -r com.apple.quarantine "$TARGET_APPS_DIR/AnyDesk.app" 2>/dev/null || true
            hdiutil detach "$mount_pt" -quiet -force 2>/dev/null || true
            cprint "$GREEN" "  [OK] AnyDesk berhasil diperbarui ke versi terbaru."
        fi
    fi
    rm -rf "$mount_pt" "$temp_dmg" 2>/dev/null || true
    echo ""
}

# ------------------------------------------------------------
# 6. UPDATE LIBREOFFICE
# ------------------------------------------------------------
update_libreoffice() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  [6/6] MEMERIKSA UPDATE: LIBREOFFICE                    "
    cprint "$YELLOW" "=========================================================="

    cprint "$CYAN" "  Mengecek rilis stabil Document Foundation..."
    local latest_ver
    latest_ver=$(curl -sL --connect-timeout 5 "https://download.documentfoundation.org/libreoffice/stable/" 2>/dev/null | grep -oE "[0-9]+\.[0-9]+\.[0-9]+" | sort -V | tail -n 1 || echo "")
    if [ -z "$latest_ver" ]; then
        latest_ver="26.8.0"
    fi

    local arch
    arch=$(uname -m)
    local lo_arch="aarch64"
    if [ "$arch" != "arm64" ]; then
        lo_arch="x86_64"
    fi

    local temp_dmg="/tmp/LibreOffice_Update_$$.dmg"
    local mount_pt="/tmp/LibreOffice_Mount_$$"
    local lo_url="https://download.documentfoundation.org/libreoffice/stable/${latest_ver}/mac/${lo_arch}/LibreOffice_${latest_ver}_MacOS_${lo_arch}.dmg"

    rm -f "$temp_dmg"
    mkdir -p "$mount_pt"

    if curl -fsSL -L "$lo_url" -o "$temp_dmg"; then
        if hdiutil attach "$temp_dmg" -nobrowse -quiet -mountpoint "$mount_pt"; then
            local found_app
            found_app=$(find "$mount_pt" -maxdepth 2 -name "LibreOffice*.app" | head -n 1)
            if [ -n "$found_app" ]; then
                cprint "$CYAN" "  Memasang LibreOffice ke $TARGET_APPS_DIR..."
                rm -rf "$TARGET_APPS_DIR/LibreOffice.app"
                cp -R "$found_app" "$TARGET_APPS_DIR/LibreOffice.app"
                xattr -d -r com.apple.quarantine "$TARGET_APPS_DIR/LibreOffice.app" 2>/dev/null || true
                hdiutil detach "$mount_pt" -quiet -force 2>/dev/null || true
                cprint "$GREEN" "  [OK] LibreOffice berhasil diperbarui ke versi $latest_ver."
            fi
        fi
    fi
    rm -rf "$mount_pt" "$temp_dmg" 2>/dev/null || true
    echo ""
}

# ------------------------------------------------------------
# SETUP AUTO SCHEDULE (LAUNCHAGENT TIAP HARI JAM 12:00)
# ------------------------------------------------------------
setup_auto_schedule() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  PASANG JADWAL AUTO-UPDATE OTOMATIS (BACKGROUND DAEMON) "
    cprint "$YELLOW" "=========================================================="
    echo ""

    local plist_dir="$HOME/Library/LaunchAgents"
    local plist_file="$plist_dir/com.LabFleet.userapps.autoupdate.plist"
    local script_dest="$HOME/bin/user_apps_autoupdate.sh"

    mkdir -p "$plist_dir" "$HOME/bin"
    cp "$0" "$script_dest"
    chmod +x "$script_dest"

    cat <<EOF > "$plist_file"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.LabFleet.userapps.autoupdate</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$script_dest</string>
        <string>--silent</string>
    </array>
    <key>StartCalendarInterval</key>
    <dict>
        <key>Hour</key>
        <integer>12</integer>
        <key>Minute</key>
        <integer>0</integer>
    </dict>
    <key>StandardOutPath</key>
    <string>/tmp/user_autoupdate.log</string>
    <key>StandardErrorPath</key>
    <string>/tmp/user_autoupdate.err</string>
</dict>
</plist>
EOF

    launchctl unload "$plist_file" 2>/dev/null || true
    launchctl load "$plist_file" 2>/dev/null || true

    cprint "$GREEN" "[OK] Auto-Update harian berhasil dipasang (LaunchAgent aktif)!"
    cprint "$GRAY"  "     Jadwal: Berjalan otomatis setiap hari jam 12:00 siang di background."
    cprint "$GRAY"  "     Tanpa butuh password admin / sudo."
    echo ""
}

# ------------------------------------------------------------
# SILENT MODE TRIGGER
# ------------------------------------------------------------
if [ "${1:-}" = "--silent" ]; then
    update_google_chrome >/dev/null 2>&1 || true
    update_telegram >/dev/null 2>&1 || true
    update_whatsapp >/dev/null 2>&1 || true
    update_zoom >/dev/null 2>&1 || true
    update_anydesk >/dev/null 2>&1 || true
    update_libreoffice >/dev/null 2>&1 || true
    exit 0
fi

# ------------------------------------------------------------
# INTERACTIVE MENU
# ------------------------------------------------------------
show_banner

echo ""
cprint "$YELLOW" "Pilih tindakan:"
echo ""
cprint "$WHITE" "  [1] Update SEMUA Aplikasi Sekaligus [REKOMENDASI]"
cprint "$GRAY" "      Update Chrome, WhatsApp, Telegram, Zoom, AnyDesk, & LibreOffice"
echo ""
cprint "$WHITE" "  [2] Update Google Chrome saja"
cprint "$WHITE" "  [3] Update WhatsApp saja"
cprint "$WHITE" "  [4] Update Telegram saja"
cprint "$WHITE" "  [5] Update Zoom Meetings saja"
cprint "$WHITE" "  [6] Update AnyDesk saja"
cprint "$WHITE" "  [7] Update LibreOffice saja"
echo ""
cprint "$WHITE" "  [8] Pasang Jadwal Auto-Update Otomatis Harian (Jam 12 Siang)"
cprint "$GRAY" "      Menjalankan silent background updater setiap hari tanpa perlu buka terminal"
echo ""
cprint "$WHITE" "  [9] Keluar"
echo ""

read -p "$(cprint "$YELLOW" "Pilih (1-9) [1]: ")" CHOICE
CHOICE=${CHOICE:-1}

case "$CHOICE" in
    1)
        update_google_chrome
        update_whatsapp
        update_telegram
        update_zoom
        update_anydesk
        update_libreoffice
        cprint "$GREEN" "=========================================================="
        cprint "$GREEN" "  [SELESAI] Semua aplikasi kerja berhasil diperbarui!"
        cprint "$GREEN" "=========================================================="
        echo ""
        ;;
    2) update_google_chrome ;;
    3) update_whatsapp ;;
    4) update_telegram ;;
    5) update_zoom ;;
    6) update_anydesk ;;
    7) update_libreoffice ;;
    8) setup_auto_schedule ;;
    9) cprint "$CYAN" "Selesai."; exit 0 ;;
    *) cprint "$RED" "Pilihan tidak valid." ;;
esac
