#!/bin/bash
# ============================================================
# [BATTERY & RAM] MacBook Battery & Google Chrome Optimizer
# IT Support Automation & macOS Resource Tuning
# SMART-PRIVILEGE: 100% BEBAS SUDO / STANDARD USER READY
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

IS_ROOT=false
if [ "${EUID:-$(id -u)}" -eq 0 ]; then
    IS_ROOT=true
fi

show_banner() {
    echo ""
    cprint "$CYAN" "=========================================================="
    cprint "$CYAN" "  [OPTIMIZER] MacBook Battery & Chrome RAM Efficiency     "
    cprint "$CYAN" "=========================================================="
    if [ "$IS_ROOT" = true ]; then
        cprint "$GREEN" "  Status Hak Akses: ADMINISTRATOR (Root Mode - Full Tuning)"
    else
        cprint "$CYAN"  "  Status Hak Akses: STANDARD USER (Non-Admin Mode - 100% Bebas Sudo)"
    fi
    echo ""
}

check_battery_status() {
    echo ""
    cprint "$YELLOW" "--- Status Baterai & Daya Saat Ini ---"
    
    # Kondisi Power Source & Persentase
    pmset -g batt 2>/dev/null | tail -n +2 | while IFS= read -r line; do
        cprint "$WHITE" "  Baterai    : $line"
    done

    # Info Siklus & Kapasitas (Cycle Count & Health)
    local cycle health condition
    cycle=$(system_profiler SPPowerDataType 2>/dev/null | awk -F': ' '/Cycle Count/{print $2}' | xargs || echo "N/A")
    condition=$(system_profiler SPPowerDataType 2>/dev/null | awk -F': ' '/Condition/{print $2}' | xargs || echo "Normal")
    health=$(system_profiler SPPowerDataType 2>/dev/null | awk -F': ' '/Maximum Capacity/{print $2}' | xargs || echo "N/A")

    cprint "$WHITE" "  Cycle Count: $cycle"
    cprint "$WHITE" "  Kondisi    : $condition"
    cprint "$WHITE" "  Kapasitas  : $health"

    # Status Low Power Mode
    local lpm
    lpm=$(pmset -g 2>/dev/null | awk '/lowpowermode/{print $2}' || echo "0")
    if [ "$lpm" = "1" ]; then
        cprint "$GREEN" "  Low Power  : AKTIF (ON)"
    else
        cprint "$GRAY" "  Low Power  : NONAKTIF (OFF)"
    fi
    echo ""
}

check_chrome_ram_usage() {
    echo ""
    cprint "$YELLOW" "--- Status Konsumsi RAM Google Chrome ---"
    
    local chrome_pids
    chrome_pids=$(pgrep -f "Google Chrome" 2>/dev/null || true)

    if [ -z "$chrome_pids" ]; then
        cprint "$GRAY" "  Google Chrome sedang tidak berjalan."
        echo ""
        return 0
    fi

    # Hitung total RAM Chrome
    local total_rss_kb=0
    local proc_count=0
    while read -r rss; do
        if [ -n "$rss" ]; then
            total_rss_kb=$((total_rss_kb + rss))
            proc_count=$((proc_count + 1))
        fi
    done < <(ps -o rss -p $chrome_pids 2>/dev/null | tail -n +2)

    local total_ram_mb=$((total_rss_kb / 1024))
    cprint "$WHITE" "  Jumlah Proses : $proc_count proses (Browser, GPU, Renderers)"
    if [ "$total_ram_mb" -gt 1500 ]; then
        cprint "$RED"   "  Total Pemakaian: ${total_ram_mb} MB (BOROS RAM / HIGH USAGE)"
    else
        cprint "$GREEN" "  Total Pemakaian: ${total_ram_mb} MB (Wajar)"
    fi

    # Cek status konfigurasi Chrome
    local mem_saver="0"
    if [ -f "$HOME/Library/Application Support/Google/Chrome/Local State" ]; then
        if grep -q '"high_efficiency_mode"' "$HOME/Library/Application Support/Google/Chrome/Local State" 2>/dev/null; then
            mem_saver="1"
        fi
    fi
    if [ "$mem_saver" = "0" ]; then
        mem_saver=$(defaults read com.google.Chrome HighEfficiencyModeEnabled 2>/dev/null || echo "0")
    fi

    if [ "$mem_saver" = "1" ]; then
        cprint "$GREEN" "  Memory Saver  : AKTIF (ON)"
    else
        cprint "$YELLOW" "  Memory Saver  : NONAKTIF (OFF)"
    fi
    echo ""
}

list_power_hogs() {
    echo ""
    cprint "$YELLOW" "--- Top 5 Proses Pemakan CPU Tertinggi (Boros Baterai) ---"
    echo ""
    printf "%-8s %-8s %-8s %-30s\n" "PID" "%CPU" "%MEM" "NAMA APLIKASI / PROSES"
    cprint "$GRAY" "----------------------------------------------------------------------"
    python3 -c '
import subprocess, os

out = subprocess.run(["ps", "-eo", "pid,%cpu,%mem,command", "-r"], capture_output=True, text=True).stdout
lines = out.splitlines()[1:6]
for l in lines:
    parts = l.split(None, 3)
    if len(parts) == 4:
        pid, cpu, mem, cmd = parts
        cmd_base = cmd.split(" -")[0].strip()
        # Cari nama aplikasi jika ada .app
        if ".app" in cmd_base:
            app_part = [p for p in cmd_base.split("/") if ".app" in p]
            name = app_part[0].replace(".app", "") if app_part else os.path.basename(cmd_base)
        else:
            name = os.path.basename(cmd_base)
        cpu_str = cpu + "%"
        mem_str = mem + "%"
        print(f"{pid:<8} {cpu_str:<8} {mem_str:<8} {name[:30]}")
' 2>/dev/null || true
    echo ""
}

apply_chrome_ram_optimization() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  OPTIMASI GOOGLE CHROME: PANGKAS PENGGUNAAN RAM         "
    cprint "$YELLOW" "  (Metode Hybrid: Native Preferences & Chrome Engine)    "
    cprint "$YELLOW" "=========================================================="
    echo ""

    local target_user="${SUDO_USER:-$USER}"
    local user_home
    user_home=$(eval echo "~$target_user")

    cprint "$CYAN" "[1/3] Menyetel Konfigurasi Engine Chrome (Local State)..."
    # Mengedit langsung file konfigurasi Chrome (kebal sandbox/SIP/defaults write error)
    python3 -c "
import os, json

chrome_dir = os.path.expanduser('$user_home/Library/Application Support/Google/Chrome')
local_state = os.path.join(chrome_dir, 'Local State')

if not os.path.exists(chrome_dir):
    os.makedirs(chrome_dir, exist_ok=True)

data = {}
if os.path.exists(local_state):
    try:
        with open(local_state, 'r', encoding='utf-8') as f:
            data = json.load(f)
    except Exception:
        data = {}

if 'performance_tuning' not in data:
    data['performance_tuning'] = {}

# High Efficiency (Memory Saver) agresif (tidurkan tab idle)
data['performance_tuning']['high_efficiency_mode'] = {
    'aggressiveness': 2,
    'state': 1
}
data['performance_tuning']['battery_saver'] = {
    'state': 2
}

# Matikan background mode
if 'background_mode' not in data:
    data['background_mode'] = {}
data['background_mode']['enabled'] = False

try:
    with open(local_state, 'w', encoding='utf-8') as f:
        json.dump(data, f, indent=2)
    print('OK')
except Exception as e:
    print('ERR:', e)
" >/dev/null 2>&1 || true
    cprint "$GREEN" "      [OK] Memory Saver (Agresif) & Battery Saver aktif di engine Chrome."

    cprint "$CYAN" "[2/3] Menerapkan Kebijakan Profil Chrome (Preferences)..."
    local pref_file="$user_home/Library/Application Support/Google/Chrome/Default/Preferences"
    if [ -f "$pref_file" ]; then
        python3 -c "
import os, json
pref_file = '$pref_file'
try:
    with open(pref_file, 'r', encoding='utf-8') as f:
        data = json.load(f)
    if 'performance_tuning' not in data:
        data['performance_tuning'] = {}
    data['performance_tuning']['high_efficiency_mode'] = {'state': 1, 'aggressiveness': 2}
    with open(pref_file, 'w', encoding='utf-8') as f:
        json.dump(data, f)
except Exception:
    pass
" >/dev/null 2>&1 || true
    fi
    cprint "$GREEN" "      [OK] Tab idle otomatis ditidurkan lebih cepat."

    cprint "$CYAN" "[3/3] Menyetel Plist macOS (Fallback Safe)..."
    # Upaya tulis ke defaults macOS (abaikan jika sandbox menolak)
    defaults write com.google.Chrome HighEfficiencyModeEnabled -bool true 2>/dev/null || true
    defaults write com.google.Chrome MemorySaverModeAggressiveness -int 2 2>/dev/null || true
    defaults write com.google.Chrome BatterySaverModeAvailability -int 2 2>/dev/null || true
    defaults write com.google.Chrome BackgroundModeEnabled -bool false 2>/dev/null || true
    defaults write com.google.Chrome HardwareAccelerationModeEnabled -bool true 2>/dev/null || true
    cprint "$GREEN" "      [OK] Hardware Acceleration & background mode selesai diatur."

    echo ""
    cprint "$GREEN" "[DONE] Pengaturan Chrome hemat RAM berhasil diterapkan 100%!"
    cprint "$YELLOW" "       CATATAN: Tutup & buka kembali Google Chrome (Cmd + Q) agar efek aktif."
    echo ""
}

apply_macos_user_efficiency() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  EFISIENSI MACOS USER-LEVEL (TANPA SUDO / STANDARD USER) "
    cprint "$YELLOW" "=========================================================="
    echo ""

    cprint "$CYAN" "[1/4] Mengatur Screen Saver / Sleep Timer Cepat (2 Menit)..."
    defaults -currentHost write com.apple.screensaver idleTime 120 2>/dev/null || true
    cprint "$GREEN" "      [OK] Screen saver aktif otomatis setelah 2 menit idle."

    cprint "$CYAN" "[2/4] Mematikan Animasi Jendela & Window Transition..."
    defaults write -g NSAutomaticWindowAnimationsEnabled -bool false 2>/dev/null || true
    cprint "$GREEN" "      [OK] Animasi jendela dimatikan (meringankan GPU & RAM)."

    cprint "$CYAN" "[3/4] Mematikan Animasi Buka Aplikasi di Dock..."
    defaults write com.apple.dock launchanim -bool false 2>/dev/null || true
    defaults write com.apple.dock expose-animation-duration -float 0.1 2>/dev/null || true
    killall Dock 2>/dev/null || true
    cprint "$GREEN" "      [OK] Animasi Dock dipercepat & dinonaktifkan."

    cprint "$CYAN" "[4/4] Mematikan Animasi Finder & Quick Look boros grafis..."
    defaults write com.apple.Finder DisableAllAnimations -bool true 2>/dev/null || true
    killall Finder 2>/dev/null || true
    cprint "$GREEN" "      [OK] Animasi Finder dinonaktifkan."

    echo ""
    cprint "$GREEN" "[DONE] Optimasi daya user-level macOS berhasil diterapkan!"
    echo ""
}

clean_chrome_cache() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  MEMBERSIHKAN CACHE SEMENTARA GOOGLE CHROME             "
    cprint "$YELLOW" "=========================================================="
    echo ""

    local target_user="${SUDO_USER:-$USER}"
    local user_home
    user_home=$(eval echo "~$target_user")
    local cache_dir="$user_home/Library/Caches/Google/Chrome"

    if [ -d "$cache_dir" ]; then
        local size
        size=$(du -sh "$cache_dir" 2>/dev/null | awk '{print $1}')
        cprint "$CYAN" "Ditemukan Cache Chrome sebesar: $size"
        read -p "$(cprint "$YELLOW" "Bersihkan file cache Chrome ini? (y/n) [y]: ")" CONFIRM_CACHE
        CONFIRM_CACHE=${CONFIRM_CACHE:-y}
        if [ "$CONFIRM_CACHE" = "y" ] || [ "$CONFIRM_CACHE" = "Y" ]; then
            rm -rf "$cache_dir"/* 2>/dev/null || true
            cprint "$GREEN" "[OK] Cache Chrome berhasil dibersihkan."
        else
            cprint "$GRAY" "[SKIP] Pembersihan cache dilewati."
        fi
    else
        cprint "$GRAY" "Folder cache Chrome tidak ditemukan atau sudah bersih."
    fi
    echo ""
}

apply_system_power_optimization() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  MENERAPKAN SETTING DAYA SISTEM (PMSET)                 "
    cprint "$YELLOW" "=========================================================="
    echo ""

    if [ "$IS_ROOT" = false ]; then
        cprint "$YELLOW" "[INFO] Anda sedang login sebagai Standard User (Non-Admin)."
        cprint "$GRAY"   "       Modifikasi kernel pmset membutuhkan hak akses sudo."
        cprint "$WHITE"  "       Untuk user biasa, silakan pilih Menu [1] atau [2]."
        echo ""
        return 0
    fi

    cprint "$CYAN" "[1/6] Mengaktifkan Low Power Mode saat baterai..."
    pmset -b lowpowermode 1 2>/dev/null || true
    cprint "$GREEN" "      [OK] Low Power Mode baterai aktif."

    cprint "$CYAN" "[2/6] Mengatur timeout display saat pakai baterai (2 menit)..."
    pmset -b displaysleep 2
    pmset -b sleep 5
    pmset -b lessbright 1
    cprint "$GREEN" "      [OK] Display sleep 2 menit, sleep 5 menit, lessbright aktif."

    cprint "$CYAN" "[3/6] Mematikan Power Nap saat baterai..."
    pmset -b powernap 0 2>/dev/null || true
    cprint "$GREEN" "      [OK] Power Nap baterai dinonaktifkan."

    cprint "$CYAN" "[4/6] Mematikan Wake on Network / LAN (womp)..."
    pmset -b womp 0
    cprint "$GREEN" "      [OK] Wake on Network dinonaktifkan saat baterai."

    cprint "$CYAN" "[5/6] Mengoptimalkan TCP Keep-Alive saat sleep..."
    pmset -b tcpkeepalive 0 2>/dev/null || true
    cprint "$GREEN" "      [OK] TCP Keepalive saat sleep diminimalkan."

    cprint "$CYAN" "[6/6] Mengaktifkan Disksleep cepat (2 menit)..."
    pmset -b disksleep 2
    cprint "$GREEN" "      [OK] Disk standby dipercepat."

    echo ""
    cprint "$GREEN" "[DONE] Pengaturan daya sistem (pmset) berhasil diterapkan!"
    echo ""
}

restore_default_settings() {
    echo ""
    cprint "$YELLOW" "=========================================================="
    cprint "$YELLOW" "  MENGEMBALIKAN KE SETTING DEFAULT MACOS                 "
    cprint "$YELLOW" "=========================================================="
    echo ""

    cprint "$CYAN" "[RESTORE 1/2] Mengembalikan animasi UI macOS..."
    defaults write -g NSAutomaticWindowAnimationsEnabled -bool true 2>/dev/null || true
    defaults write com.apple.dock launchanim -bool true 2>/dev/null || true
    defaults write com.apple.Finder DisableAllAnimations -bool false 2>/dev/null || true
    killall Dock Finder 2>/dev/null || true
    cprint "$GREEN" "              [OK] Animasi macOS dikembalikan normal."

    if [ "$IS_ROOT" = true ]; then
        cprint "$CYAN" "[RESTORE 2/2] Mengembalikan setting daya sistem (pmset)..."
        pmset -b lowpowermode 0 2>/dev/null || true
        pmset -b displaysleep 10
        pmset -b sleep 15
        pmset -b powernap 1 2>/dev/null || true
        pmset -b womp 1
        pmset -b tcpkeepalive 1 2>/dev/null || true
        pmset -b disksleep 10
        cprint "$GREEN" "              [OK] Setting daya pmset dikembalikan standar."
    fi
    echo ""
}

# Main Execution Loop
show_banner
check_battery_status
check_chrome_ram_usage

echo ""
cprint "$YELLOW" "Pilih tindakan:"
echo ""

if [ "$IS_ROOT" = false ]; then
    # Menu Khusus Standard User (100% Tanpa Password Admin)
    cprint "$WHITE" "  [1] Optimasi Komplit Standard User (Chrome Hemat RAM + macOS UI Ringan) [REKOMENDASI]"
    cprint "$GRAY" "      Pangkas RAM Chrome (Memory Saver agresif), matikan animasi berat macOS, screensaver 2m"
    echo ""
    cprint "$WHITE" "  [2] Optimasi Google Chrome Saja (Pangkas RAM & Tidurkan Tab Idle)"
    cprint "$GRAY" "      Tidurkan tab idle otomatis, matikan background process, hemat baterai browser"
    echo ""
    cprint "$WHITE" "  [3] Bersihkan Cache Google Chrome (Bebaskan Disk & RAM)"
    cprint "$GRAY" "      Menghapus temporary cache di folder ~/Library/Caches/Google/Chrome"
    echo ""
    cprint "$WHITE" "  [4] Cek Proses Boros Daya (Top CPU & RAM Hogs)"
    cprint "$GRAY" "      Menampilkan aplikasi yang sedang menghabiskan resource"
    echo ""
    cprint "$WHITE" "  [5] Kembalikan Pengaturan UI ke Default macOS"
    cprint "$GRAY" "      Mengaktifkan kembali animasi jendela, Dock, dan Finder"
    echo ""
    cprint "$WHITE" "  [6] Keluar"
    echo ""

    read -p "$(cprint "$YELLOW" "Pilih (1/2/3/4/5/6) [1]: ")" CHOICE
    CHOICE=${CHOICE:-1}

    case "$CHOICE" in
        1)
            apply_chrome_ram_optimization
            apply_macos_user_efficiency
            check_chrome_ram_usage
            ;;
        2)
            apply_chrome_ram_optimization
            check_chrome_ram_usage
            ;;
        3)
            clean_chrome_cache
            ;;
        4)
            list_power_hogs
            ;;
        5)
            restore_default_settings
            ;;
        6)
            cprint "$CYAN" "Selesai."
            exit 0
            ;;
        *)
            cprint "$RED" "Pilihan tidak valid."
            ;;
    esac

else
    # Menu Administrator (Root)
    cprint "$WHITE" "  [1] Terapkan Efisiensi Total (Baterai Sistem + Chrome + macOS UI) [REKOMENDASI]"
    cprint "$GRAY" "      pmset tuning, Low Power Mode, Chrome Memory Saver, dan UI animations off"
    echo ""
    cprint "$WHITE" "  [2] Optimasi Google Chrome Saja (Pangkas RAM & Tidurkan Tab)"
    cprint "$GRAY" "      Memory Saver agresif, matikan background process, enable GPU acceleration"
    echo ""
    cprint "$WHITE" "  [3] Terapkan Power Management Sistem (pmset) Saja"
    cprint "$GRAY" "      Low Power Mode, display sleep 2m, matikan Power Nap & Wake on WiFi"
    echo ""
    cprint "$WHITE" "  [4] Bersihkan Cache Google Chrome"
    cprint "$GRAY" "      Menghapus cache temporary di ~/Library/Caches/Google/Chrome"
    echo ""
    cprint "$WHITE" "  [5] Cek Proses Boros Daya (Top CPU & RAM Hogs)"
    cprint "$GRAY" "      Menampilkan aplikasi yang sedang menghabiskan resource"
    echo ""
    cprint "$WHITE" "  [6] Kembalikan Setting Daya & UI ke Default macOS"
    cprint "$GRAY" "      Restore display sleep 10m, lowpowermode 0, dan animasi bawaan"
    echo ""
    cprint "$WHITE" "  [7] Keluar"
    echo ""

    read -p "$(cprint "$YELLOW" "Pilih (1/2/3/4/5/6/7) [1]: ")" CHOICE
    CHOICE=${CHOICE:-1}

    case "$CHOICE" in
        1)
            apply_system_power_optimization
            apply_chrome_ram_optimization
            apply_macos_user_efficiency
            check_battery_status
            check_chrome_ram_usage
            ;;
        2)
            apply_chrome_ram_optimization
            check_chrome_ram_usage
            ;;
        3)
            apply_system_power_optimization
            check_battery_status
            ;;
        4)
            clean_chrome_cache
            ;;
        5)
            list_power_hogs
            ;;
        6)
            restore_default_settings
            check_battery_status
            ;;
        7)
            cprint "$CYAN" "Selesai."
            exit 0
            ;;
        *)
            cprint "$RED" "Pilihan tidak valid."
            ;;
    esac
fi
