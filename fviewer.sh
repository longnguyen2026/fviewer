#!/usr/bin/env bash
# ==============================================================================
# Script: fviewer.sh (install-fviewer.sh)
# Mô tả: Tự động nhận diện Linux Mint & Kubuntu, kiểm soát quyền cài đặt,
#        hỗ trợ gỡ bỏ bản cũ, cài mới gói FViewer (.deb) tương thích và
#        làm mới toàn diện icon trên Menu + màn hình Desktop.
# Tác giả: longnguyen2026
# ==============================================================================

set -euo pipefail

# Cấu hình URL mặc định cho từng hệ điều hành (có thể ghi đè qua biến môi trường)
BASE_RELEASE_URL="https://github.com/longnguyen2026/fviewer/releases/latest/download"
FVIEWER_URL_KUBUNTU="${FVIEWER_URL_KUBUNTU:-${BASE_RELEASE_URL}/fviewer_0.1.1_amd64.deb}"
FVIEWER_URL_MINT="${FVIEWER_URL_MINT:-${BASE_RELEASE_URL}/fviewer_0.1.1_mint_amd64.deb}"

TEMP_DEB="/tmp/fviewer_latest_amd64.deb"

# Màu hiển thị terminal
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log_info()    { echo -e "${BLUE}[INFO]${NC} $1"; }
log_warn()    { echo -e "${YELLOW}[WARN]${NC} $1"; }
log_success() { echo -e "${GREEN}[OK]${NC} $1"; }
log_error()   { echo -e "${RED}[ERROR]${NC} $1" >&2; }

# ==============================================================================
# 0. Nhận diện chính xác hệ điều hành (Linux Mint vs Kubuntu)
# ==============================================================================
OS_TYPE="unknown"
DISTRO_ID=""
DISTRO_NAME=""
VARIANT_ID=""

if [ -f /etc/os-release ]; then
    DISTRO_ID=$(grep -E '^ID=' /etc/os-release | cut -d'=' -f2 | tr -d '"' | tr '[:upper:]' '[:lower:]' || true)
    DISTRO_NAME=$(grep -E '^NAME=' /etc/os-release | cut -d'=' -f2 | tr -d '"' | tr '[:upper:]' '[:lower:]' || true)
    VARIANT_ID=$(grep -E '^VARIANT_ID=' /etc/os-release | cut -d'=' -f2 | tr -d '"' | tr '[:upper:]' '[:lower:]' || true)
fi

if [ "$DISTRO_ID" = "linuxmint" ]; then
    OS_TYPE="mint"
elif [ "$DISTRO_ID" = "ubuntu" ] && { [[ "$DISTRO_NAME" == *"kubuntu"* ]] || [ "$VARIANT_ID" = "kubuntu" ] || command -v plasmashell &>/dev/null; }; then
    OS_TYPE="kubuntu"
else
    OS_TYPE="${DISTRO_ID:-linux}"
fi

log_info "Hệ điều hành nhận diện: ${OS_TYPE^^} (ID=${DISTRO_ID})"

# ==============================================================================
# 1. Kiểm soát quyền cài đặt/gỡ bỏ trên Linux Mint (Cho phép Kubuntu tự do)
# ==============================================================================
CURR_USER="$(whoami)"
PREV_SUDO_USER="${SUDO_USER:-}"
LOGIN_USER="$(logname 2>/dev/null || true)"

if [ "$OS_TYPE" = "mint" ]; then
    PARENT_USER="$(ps -o user= -p "$PPID" 2>/dev/null | tr -d ' ' || true)"

    if [ -n "${SSH_CONNECTION:-}" ]; then
        SSH_ORIGIN_USER="${PREV_SUDO_USER:-$CURR_USER}"
        if [ "$SSH_ORIGIN_USER" != "it" ] && [ "$SSH_ORIGIN_USER" != "root" ]; then
            log_error "Từ chối thao tác qua SSH: Tài khoản '${SSH_ORIGIN_USER}' không có quyền quản lý FViewer trên Linux Mint."
            exit 1
        fi
        log_info "Phát hiện phiên quản trị SSH hợp lệ (${SSH_ORIGIN_USER}). Cho phép tiếp tục..."
    else
        ACTIVE_SESSIONS="$(loginctl list-sessions --no-legend 2>/dev/null | awk '{print $3}' | tr '\n' ' ')"
        IS_ALLOWED=true

        for CHECK_U in "$CURR_USER" "$PREV_SUDO_USER" "$LOGIN_USER" "$PARENT_USER"; do
            [ -z "$CHECK_U" ] && continue
            if [ "$CHECK_U" != "it" ] && [ "$CHECK_U" != "root" ]; then
                IS_ALLOWED=false
                break
            fi
        done

        for SESS_U in $ACTIVE_SESSIONS; do
            if [ "$SESS_U" != "it" ] && [ "$SESS_U" != "root" ]; then
                IS_ALLOWED=false
                break
            fi
        done

        if [ "$IS_ALLOWED" != true ]; then
            log_error "Từ chối thao tác: Trên Linux Mint chỉ cho phép tài khoản 'it' cài đặt hoặc gỡ FViewer."
            log_info "Phát hiện phiên làm việc gốc không thuộc 'it' (không chấp nhận chuyển quyền qua 'su it' hoặc 'sudo')."
            log_info "Vui lòng đăng xuất (Log Out) hoàn toàn tài khoản hiện tại và đăng nhập trực tiếp bằng 'it'."
            exit 1
        fi
    fi
fi


# ==============================================================================
# 2. Kiểm tra quyền thực thi (root hoặc sudo)
# ==============================================================================
if [ "$(id -u)" -ne 0 ]; then
    SUDO="sudo"
    $SUDO -v
else
    SUDO=""
fi

# ==============================================================================
# Hàm làm mới cache Desktop & Icon toàn diện (Menu + Màn hình Desktop)
# ==============================================================================
refresh_desktop_cache() {
    # 1. Cập nhật database menu ứng dụng hệ thống
    if command -v update-desktop-database &>/dev/null; then
        $SUDO update-desktop-database -q /usr/share/applications || true
    fi

    # 2. Cập nhật GTK icon cache cho hicolor và các theme phổ biến trên Mint/Ubuntu
    if command -v gtk-update-icon-cache &>/dev/null; then
        $SUDO gtk-update-icon-cache -f -t /usr/share/icons/hicolor 2>/dev/null || true
        for THEME_DIR in /usr/share/icons/Mint-Y* /usr/share/icons/Mint-X* /usr/share/icons/breeze*; do
            [ -f "${THEME_DIR}/index.theme" ] && $SUDO gtk-update-icon-cache -f -t "$THEME_DIR" 2>/dev/null || true
        done
    fi

    # 3. Cập nhật cache menu & icon của Kubuntu (KDE Plasma 6 / Plasma 5)
    if [ "$OS_TYPE" = "kubuntu" ]; then
        TARGET_KDE_USER="${LOGIN_USER:-${PREV_SUDO_USER:-$CURR_USER}}"
        if [ -n "$TARGET_KDE_USER" ] && [ "$TARGET_KDE_USER" != "root" ]; then
            KDE_UID=$(id -u "$TARGET_KDE_USER" 2>/dev/null || true)
            if [ -n "$KDE_UID" ] && [ -S "/run/user/${KDE_UID}/bus" ]; then
                if command -v kbuildsycoca6 &>/dev/null; then
                    sudo -u "$TARGET_KDE_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${KDE_UID}/bus" \
                        kbuildsycoca6 --noincremental >/dev/null 2>&1 || true
                elif command -v kbuildsycoca5 &>/dev/null; then
                    sudo -u "$TARGET_KDE_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${KDE_UID}/bus" \
                        kbuildsycoca5 --noincremental >/dev/null 2>&1 || true
                fi
            fi
        fi
    fi

    # 4. Làm mới phiên Cinnamon & trình quản lý màn hình Desktop (Nemo) trên Linux Mint
    if [ "$OS_TYPE" = "mint" ] && [ -z "${SSH_CONNECTION:-}" ]; then
        TARGET_UI_USER="${LOGIN_USER:-${PREV_SUDO_USER:-$CURR_USER}}"
        if [ -n "$TARGET_UI_USER" ] && [ "$TARGET_UI_USER" != "root" ]; then
            TARGET_UID=$(id -u "$TARGET_UI_USER" 2>/dev/null || true)
            if [ -n "$TARGET_UID" ] && [ -S "/run/user/${TARGET_UID}/bus" ]; then
                # Reload theme/icon của Menu Cinnamon
                sudo -u "$TARGET_UI_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" \
                    gdbus call --session --dest org.Cinnamon --object-path /org/Cinnamon \
                    --method org.Cinnamon.Eval "Main.themeManager._changeTheme();" >/dev/null 2>&1 || true

                # Đồng bộ lại shortcut ngoài màn hình Desktop (nếu có) và cấp quyền tin cậy (trusted)
                USER_HOME=$(getent passwd "$TARGET_UI_USER" | cut -d: -f6)
                SYS_DESKTOP=$(ls /usr/share/applications/*fviewer*.desktop /usr/share/applications/*linuxviewer*.desktop 2>/dev/null | head -n 1 || true)
                if [ -n "$USER_HOME" ] && [ -d "${USER_HOME}/Desktop" ]; then
                    for DESK_SHORTCUT in "${USER_HOME}/Desktop/"*fviewer*.desktop "${USER_HOME}/Desktop/"*linuxviewer*.desktop; do
                        [ -f "$DESK_SHORTCUT" ] || continue
                        if [ -n "$SYS_DESKTOP" ]; then
                            cp -f "$SYS_DESKTOP" "$DESK_SHORTCUT"
                            chown "${TARGET_UI_USER}:${TARGET_UI_USER}" "$DESK_SHORTCUT"
                            chmod +x "$DESK_SHORTCUT"
                            sudo -u "$TARGET_UI_USER" DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/${TARGET_UID}/bus" \
                                gio set "$DESK_SHORTCUT" metadata::trusted true 2>/dev/null || true
                        fi
                    done
                fi
            fi
        fi
    fi
}

# ==============================================================================
# 3. Kiểm tra nếu FViewer đã cài đặt -> Cho phép chọn gỡ bỏ và cài mới
# ==============================================================================
IS_INSTALLED=false
INSTALLED_VER=""

if dpkg-query -W -f='${Status}' fviewer 2>/dev/null | grep -q "install ok installed"; then
    IS_INSTALLED=true
    INSTALLED_VER=$(dpkg-query -W -f='${Version}' fviewer 2>/dev/null || echo "không rõ")
elif command -v fviewer &>/dev/null || [ -f /usr/local/bin/fviewer ] || [ -f /usr/bin/fviewer ]; then
    IS_INSTALLED=true
    INSTALLED_VER="bản cài thủ công"
fi

if [ "$IS_INSTALLED" = true ]; then
    echo ""
    log_warn "Hệ thống đang cài đặt sẵn FViewer (Phiên bản: ${INSTALLED_VER})."
    echo -e "  ${CYAN}[1]${NC} Gỡ bỏ FViewer hiện tại"
    echo -e "  ${CYAN}[0]${NC} Thoát (Giữ nguyên bản hiện tại)"

    if [ -r /dev/tty ]; then
        read -rp "Nhập lựa chọn của bạn [1/0]: " CHOICE_REMOVE </dev/tty
    else
        read -rp "Nhập lựa chọn của bạn [1/0]: " CHOICE_REMOVE
    fi

    if [ "${CHOICE_REMOVE:-}" != "1" ]; then
        log_info "Đã hủy thao tác. Giữ nguyên FViewer trên hệ thống."
        exit 0
    fi

    log_info "Đang dừng các tiến trình FViewer đang chạy (nếu có)..."
    # Chỉ diệt đúng binary 'fviewer', tuyệt đối không dùng 'pkill -f' để tránh tự giết script fviewer.sh
    $SUDO killall -9 fviewer 2>/dev/null || $SUDO pkill -x fviewer 2>/dev/null || true
   

    log_info "Đang gỡ bỏ FViewer khỏi hệ thống..."
    if dpkg-query -W -f='${Status}' fviewer 2>/dev/null | grep -q "install ok"; then
        $SUDO apt-get purge -y fviewer || $SUDO dpkg --purge fviewer || true
        $SUDO apt-get autoremove -y >/dev/null 2>&1 || true
    fi

    # Dọn dẹp các file thủ công còn sót lại
    $SUDO rm -f /usr/local/bin/fviewer /usr/bin/fviewer \
                 /usr/share/applications/fviewer.desktop \
                 /usr/share/applications/io.github.linuxviewer.desktop \
                 /usr/share/pixmaps/*fviewer* \
                 /usr/share/pixmaps/*linuxviewer* 2>/dev/null || true

    refresh_desktop_cache
    log_success "Đã gỡ bỏ hoàn toàn FViewer khỏi hệ thống!"

    echo ""
    echo -e "Bạn có muốn tiến hành cài mới FViewer ngay bây giờ không?"
    echo -e "  ${CYAN}[1]${NC} Cài mới FViewer"
    echo -e "  ${CYAN}[0]${NC} Thoát (Không cài lại)"

    if [ -r /dev/tty ]; then
        read -rp "Nhập lựa chọn của bạn [1/0]: " CHOICE_INSTALL </dev/tty
    else
        read -rp "Nhập lựa chọn của bạn [1/0]: " CHOICE_INSTALL
    fi

    if [ "${CHOICE_INSTALL:-}" != "1" ]; then
        log_info "Hoàn tất gỡ bỏ. Kết thúc script."
        exit 0
    fi

    echo ""
    log_info "Tiếp tục chuyển sang bước tải và cài mới FViewer..."
fi

# ==============================================================================
# 4. Đảm bảo có curl hoặc wget
# ==============================================================================
if ! command -v curl &>/dev/null && ! command -v wget &>/dev/null; then
    log_info "Đang cài đặt curl..."
    $SUDO apt-get update -y
    $SUDO apt-get install -y curl
fi

# ==============================================================================
# 5. Chọn URL và tải gói FViewer .deb tương ứng với từng Distro
# ==============================================================================
download_file() {
    local url="$1"
    local out="$2"
    if command -v curl &>/dev/null; then
        curl -fL --progress-bar "$url" -o "$out"
    else
        wget --show-progress -qO "$out" "$url"
    fi
}

if [ -n "${FVIEWER_URL:-}" ]; then
    TARGET_URL="$FVIEWER_URL"
    log_info "Sử dụng URL tùy chỉnh: ${TARGET_URL}"
    download_file "$TARGET_URL" "$TEMP_DEB"
elif [ "$OS_TYPE" = "mint" ]; then
    log_info "Đang tải gói FViewer tối ưu cho Linux Mint: ${FVIEWER_URL_MINT}"
    if ! download_file "$FVIEWER_URL_MINT" "$TEMP_DEB" 2>/dev/null; then
        log_warn "Chưa tìm thấy bản tách riêng cho Mint, chuyển sang dùng gói chuẩn: ${FVIEWER_URL_KUBUNTU}"
        download_file "$FVIEWER_URL_KUBUNTU" "$TEMP_DEB"
    fi
else
    log_info "Đang tải gói FViewer cho ${OS_TYPE^^}: ${FVIEWER_URL_KUBUNTU}"
    download_file "$FVIEWER_URL_KUBUNTU" "$TEMP_DEB"
fi

if [ ! -s "${TEMP_DEB}" ]; then
    log_error "File tải về rỗng hoặc liên kết không khả dụng!"
    exit 1
fi

# ==============================================================================
# 6. Xử lý PPA không tương thích và cập nhật danh sách gói APT
# ==============================================================================
REFIND_PPA="ppa:rodsmith/refind"
REFIND_PATTERN="ppa.launchpadcontent.net/rodsmith/refind"

if grep -Rqs "$REFIND_PATTERN" /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null; then
    log_info "Phát hiện PPA rodsmith/refind. Đang vô hiệu hóa nguồn PPA không tương thích..."
    REFIND_REMOVED=false

    if command -v add-apt-repository >/dev/null 2>&1; then
        if $SUDO add-apt-repository -y --remove "$REFIND_PPA"; then
            REFIND_REMOVED=true
        fi
    fi

    if [ "$REFIND_REMOVED" != true ]; then
        for SOURCE_FILE in /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
            [ -f "$SOURCE_FILE" ] || continue
            $SUDO python3 -c '
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
pattern = sys.argv[2]
content = path.read_text()
if path.suffix == ".list":
    output = [("# disabled by FViewer installer: " + l) if (pattern in l and not l.lstrip().startswith("#")) else l for l in content.splitlines()]
    result = "\n".join(output) + ("\n" if content.endswith("\n") else "")
else:
    blocks = re.split(r"(?m)(?=^\S)", content)
    for idx, block in enumerate(blocks):
        if pattern in block and not re.search(r"(?mi)^Enabled:\s*no\s*$", block):
            block = block.rstrip() + "\nEnabled: no\n"
        blocks[idx] = block
    result = "".join(blocks)
path.write_text(result)
' "$SOURCE_FILE" "$REFIND_PATTERN"
        done
    fi

    if grep -Rqs "$REFIND_PATTERN" /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null; then
        log_warn "Không thể tự động vô hiệu hóa PPA rodsmith/refind. Tiếp tục cập nhật APT..."
    else
        log_success "Đã vô hiệu hóa PPA rodsmith/refind không tương thích."
    fi
fi

log_info "Đang cập nhật danh sách gói APT..."
if ! $SUDO apt-get update -y; then
    log_warn "apt-get update còn lỗi ở repository khác. Tiếp tục thử cài FViewer..."
fi

# ==============================================================================
# 7. Cài đặt gói FViewer và kiểm tra trạng thái
# ==============================================================================
log_info "Đang cài đặt FViewer vào hệ thống..."
if ! $SUDO apt-get install -y "${TEMP_DEB}"; then
    log_warn "Cài bằng APT chưa thành công. Thử cài qua dpkg và tự sửa dependencies..."
    $SUDO dpkg -i "${TEMP_DEB}" || true
    if ! $SUDO apt-get install -f -y; then
        log_error "Không thể tự động khắc phục dependencies. Giữ lại file tại: ${TEMP_DEB}"
        exit 1
    fi
fi

if ! dpkg-query -W -f='${Status}' fviewer 2>/dev/null | grep -q "install ok installed"; then
    log_error "Không tìm thấy package fviewer ở trạng thái đã cài đặt. Giữ lại file tại: ${TEMP_DEB}"
    exit 1
fi

# ==============================================================================
# 8. Chép icon dự phòng vào pixmaps, làm mới cache Menu/Desktop & dọn dẹp
# ==============================================================================
log_info "Làm mới cơ sở dữ liệu desktop entry và icon cache..."

DESKTOP_FILE=$(ls /usr/share/applications/*fviewer*.desktop /usr/share/applications/*linuxviewer*.desktop 2>/dev/null | head -n 1 || true)
if [ -n "$DESKTOP_FILE" ]; then
    ICON_NAME=$(grep -E '^Icon=' "$DESKTOP_FILE" | head -n 1 | cut -d'=' -f2 | tr -d '[:space:]')
    if [ -n "$ICON_NAME" ] && [[ "$ICON_NAME" != /* ]]; then
        FOUND_ICON=$(find /usr/share/icons/hicolor -type f \( -name "${ICON_NAME}.png" -o -name "${ICON_NAME}.svg" \) 2>/dev/null | sort -r | head -n 1 || true)
        if [ -n "$FOUND_ICON" ]; then
            EXT="${FOUND_ICON##*.}"
            $SUDO cp -f "$FOUND_ICON" "/usr/share/pixmaps/${ICON_NAME}.${EXT}" 2>/dev/null || true
        fi
    fi
fi

refresh_desktop_cache

rm -f "${TEMP_DEB}"
log_success "FViewer đã được cài đặt thành công trên ${OS_TYPE^^}!"
