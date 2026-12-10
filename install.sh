#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${SCRIPT_DIR}/config"
FCITX5_DIR="${SCRIPT_DIR}/fcitx5"
SHARED_RIME_DATA="/usr/share/rime-data"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
FRAMEWORK="fcitx5"

usage() {
  cat <<'EOF'
用法：./install.sh [--fcitx5 | --ibus]

選項：
  --fcitx5   部署為 Fcitx5 + Rime（預設，可修正滑鼠切換視窗殘留未選字問題）
  --ibus     部署為 IBus + Rime
  -h, --help 顯示此說明
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --fcitx5)
      FRAMEWORK="fcitx5"
      shift
      ;;
    --ibus)
      FRAMEWORK="ibus"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "錯誤：未知選項 '$1'" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ ! -d "${CONFIG_DIR}" ]]; then
  echo "錯誤：找不到設定檔目錄 ${CONFIG_DIR}" >&2
  exit 1
fi

is_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"
}

install_packages() {
  local -n _req=$1
  local -n _opt=$2
  local missing=()

  for pkg in "${_req[@]}"; do
    if is_installed "${pkg}"; then
      echo "    [已安裝] ${pkg}（略過）"
    else
      missing+=("${pkg}")
    fi
  done

  for pkg in "${_opt[@]}"; do
    if is_installed "${pkg}"; then
      echo "    [已安裝] ${pkg}（略過）"
    elif apt-cache show "${pkg}" >/dev/null 2>&1; then
      missing+=("${pkg}")
    else
      echo "    [略過] apt 套件庫無 ${pkg}；本專案 config/ 已內含 quick5.schema.yaml 與 ms_quick.dict.yaml。"
    fi
  done

  if [[ ${#missing[@]} -gt 0 ]]; then
    echo "    更新套件索引 (apt-get update)..."
    sudo apt-get update

    local install_list=()
    for pkg in "${missing[@]}"; do
      if apt-cache show "${pkg}" >/dev/null 2>&1; then
        install_list+=("${pkg}")
      elif [[ "${pkg}" == "rime-data-quick" ]]; then
        echo "    [略過] apt 套件庫無 ${pkg}；本專案 config/ 已內含 quick5.schema.yaml 與 ms_quick.dict.yaml。"
      else
        echo "錯誤：apt 套件庫找不到必要套件 ${pkg}" >&2
        exit 1
      fi
    done

    if [[ ${#install_list[@]} -gt 0 ]]; then
      echo "    安裝套件：${install_list[*]}"
      sudo apt-get install -y "${install_list[@]}"
    fi
  fi
}

build_rime_dir() {
  local rime_dir="$1"
  rm -rf "${rime_dir}/build"
  if command -v rime_deployer >/dev/null 2>&1 && [[ -d "${SHARED_RIME_DATA}" ]]; then
    rime_deployer --build "${rime_dir}" "${SHARED_RIME_DATA}"
    echo "    已完成 rime_deployer 預編譯。"
  fi
}

deploy_fcitx5() {
  local rime_dir="${HOME}/.local/share/fcitx5/rime"
  local fcitx5_cfg_dir="${HOME}/.config/fcitx5"
  local rime_backup="${HOME}/.local/share/fcitx5/rime.bak.${TIMESTAMP}"
  local fcitx5_backup="${HOME}/.config/fcitx5.bak.${TIMESTAMP}"

  if [[ ! -d "${FCITX5_DIR}" ]]; then
    echo "錯誤：找不到 Fcitx5 設定目錄 ${FCITX5_DIR}" >&2
    exit 1
  fi

  echo "==> [1/5] 檢查並安裝 Fcitx5 + Rime 必要套件..."
  local required_pkgs=(
    fcitx5
    fcitx5-rime
    fcitx5-config-qt
    fcitx5-frontend-gtk3
    fcitx5-frontend-gtk4
    fcitx5-frontend-qt5
    librime-plugin-lua
    im-config
  )
  local optional_pkgs=(rime-data-quick)
  install_packages required_pkgs optional_pkgs

  echo "==> [2/5] 備份既有 Fcitx5 與 Rime 設定..."
  if [[ -e "${rime_dir}" ]]; then
    cp -a "${rime_dir}" "${rime_backup}"
    echo "    已備份 Rime 設定至：${rime_backup}"
  else
    echo "    未發現既有 ${rime_dir}，略過備份。"
  fi
  if [[ -e "${fcitx5_cfg_dir}" ]]; then
    cp -a "${fcitx5_cfg_dir}" "${fcitx5_backup}"
    echo "    已備份 Fcitx5 設定至：${fcitx5_backup}"
  else
    echo "    未發現既有 ${fcitx5_cfg_dir}，略過備份。"
  fi

  echo "==> [3/5] 部署 Rime 與 Fcitx5 設定檔..."
  mkdir -p "${rime_dir}" "${fcitx5_cfg_dir}/conf"
  cp -a "${CONFIG_DIR}/." "${rime_dir}/"
  cp -a "${FCITX5_DIR}/." "${fcitx5_cfg_dir}/"

  echo "==> [4/5] 清除舊編譯快取並預編譯..."
  build_rime_dir "${rime_dir}"

  echo "==> [5/5] 設定系統預設輸入法框架為 Fcitx5（含 GNOME systemd/autostart 設定）..."
  if command -v im-config >/dev/null 2>&1; then
    im-config -n fcitx5
    echo "    已執行 im-config -n fcitx5。"
  fi

  mkdir -p "${HOME}/.config/environment.d" "${HOME}/.config/autostart"
  cat > "${HOME}/.config/environment.d/fcitx5.conf" <<'ENVEOF'
GTK_IM_MODULE=fcitx
QT_IM_MODULE=fcitx
XMODIFIERS=@im=fcitx
ENVEOF
  if [[ -f /usr/share/applications/org.fcitx.Fcitx5.desktop ]]; then
    cp -f /usr/share/applications/org.fcitx.Fcitx5.desktop "${HOME}/.config/autostart/org.fcitx.Fcitx5.desktop"
  fi

  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user set-environment GTK_IM_MODULE=fcitx QT_IM_MODULE=fcitx XMODIFIERS=@im=fcitx 2>/dev/null || true
    systemctl --user mask org.freedesktop.IBus.session.GNOME.service 2>/dev/null || true
    systemctl --user stop org.freedesktop.IBus.session.GNOME.service 2>/dev/null || true
  fi
  if command -v dbus-update-activation-environment >/dev/null 2>&1; then
    dbus-update-activation-environment --systemd GTK_IM_MODULE=fcitx QT_IM_MODULE=fcitx XMODIFIERS=@im=fcitx 2>/dev/null || true
  fi
  pkill -u "${USER}" -x ibus-daemon 2>/dev/null || true

  if pgrep -u "${USER}" -x fcitx5 >/dev/null 2>&1; then
    if command -v fcitx5-remote >/dev/null 2>&1 && fcitx5-remote -r 2>/dev/null; then
      echo "    已通知執行中的 Fcitx5 重新載入設定。"
    else
      echo "    請重新啟動 Fcitx5（fcitx5 -rd）或重新登入以載入新設定。"
    fi
  elif [[ -n "${DISPLAY:-}" || -n "${WAYLAND_DISPLAY:-}" ]]; then
    nohup fcitx5 -d >/dev/null 2>&1 &
    echo "    已啟動 Fcitx5 背景程式。"
  else
    echo "    提示：請「登出再重新登入」以套用 Fcitx5 環境變數並自動啟動 Fcitx5。"
  fi

  cat <<'EOF'

============================================================
Fcitx5 + Rime 部署完成！

若這是第一次從 IBus 切換到 Fcitx5：
1. 請先「登出 Ubuntu 再重新登入」（讓 GTK/QT/X11 環境變數切換為 fcitx）。
2. 重新登入後，按 Ctrl + Space 切換到 Rime（中州韻）。
3. 按下 Ctrl + ` 或 F4 開啟方案選單，確認選擇「微軟速成模式」即可開始使用！
   也可執行 fcitx5-configtool 微調快速鍵或外觀。
============================================================
EOF
}

deploy_ibus() {
  local rime_dir="${HOME}/.config/ibus/rime"
  local backup_dir="${HOME}/.config/ibus/rime.bak.${TIMESTAMP}"

  echo "==> [1/4] 檢查並安裝 IBus + Rime 必要套件..."
  local required_pkgs=(ibus-rime librime-plugin-lua)
  local optional_pkgs=(rime-data-quick)
  install_packages required_pkgs optional_pkgs

  echo "==> [2/4] 備份既有 Rime 設定..."
  if [[ -e "${rime_dir}" ]]; then
    cp -a "${rime_dir}" "${backup_dir}"
    echo "    已備份至：${backup_dir}"
  else
    echo "    未發現既有 ${rime_dir}，略過備份。"
  fi

  echo "==> [3/4] 部署設定檔至 ${rime_dir}..."
  mkdir -p "${rime_dir}"
  cp -a "${CONFIG_DIR}/." "${rime_dir}/"

  echo "==> [4/4] 清除舊編譯快取、重新編譯並重啟 IBus..."
  build_rime_dir "${rime_dir}"

  if command -v im-config >/dev/null 2>&1; then
    im-config -n ibus || true
  fi

  rm -f "${HOME}/.config/environment.d/fcitx5.conf" "${HOME}/.config/autostart/org.fcitx.Fcitx5.desktop"
  pkill -u "${USER}" -x fcitx5 2>/dev/null || true
  if command -v systemctl >/dev/null 2>&1; then
    systemctl --user unmask org.freedesktop.IBus.session.GNOME.service 2>/dev/null || true
    systemctl --user set-environment GTK_IM_MODULE=ibus QT_IM_MODULE=ibus XMODIFIERS=@im=ibus 2>/dev/null || true
    systemctl --user start org.freedesktop.IBus.session.GNOME.service 2>/dev/null || true
  fi
  if command -v dbus-update-activation-environment >/dev/null 2>&1; then
    dbus-update-activation-environment --systemd GTK_IM_MODULE=ibus QT_IM_MODULE=ibus XMODIFIERS=@im=ibus 2>/dev/null || true
  fi

  if command -v ibus >/dev/null 2>&1; then
    if ibus restart 2>/dev/null; then
      echo "    已執行 ibus restart。"
    else
      echo "    注意：目前無法連接 IBus 服務（可能非桌面會話），請於桌面環境執行 'ibus restart' 或重新登入。"
    fi
  else
    echo "    注意：找不到 ibus 指令，請重新登入桌面環境以載入設定。"
  fi

  cat <<'EOF'

============================================================
IBus + Rime 部署完成！請依以下步驟啟用「微軟速成模式」：

1. 開啟 Ubuntu「設定 (Settings)」→「鍵盤 (Keyboard)」→「輸入來源 (Input Sources)」。
2. 點選「+」新增輸入來源 →「中文 (Chinese)」→ 選擇「中文（Rime） / Chinese (Rime)」。
3. 切換到 Rime 輸入法後，按下 Ctrl + ` 或 F4 開啟方案選單。
4. 選擇「微軟速成模式」（預設已排在首位），即可開始使用！
============================================================
EOF
}

if [[ "${FRAMEWORK}" == "fcitx5" ]]; then
  deploy_fcitx5
else
  deploy_ibus
fi
