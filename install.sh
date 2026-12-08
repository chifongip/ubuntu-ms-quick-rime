#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${SCRIPT_DIR}/config"
RIME_DIR="${HOME}/.config/ibus/rime"
SHARED_RIME_DATA="/usr/share/rime-data"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"
BACKUP_DIR="${HOME}/.config/ibus/rime.bak.${TIMESTAMP}"

if [[ ! -d "${CONFIG_DIR}" ]]; then
  echo "錯誤：找不到設定檔目錄 ${CONFIG_DIR}" >&2
  exit 1
fi

echo "==> [1/4] 檢查並安裝必要套件..."
REQUIRED_PKGS=(ibus-rime librime-plugin-lua)
OPTIONAL_PKGS=(rime-data-quick)
MISSING_PKGS=()

is_installed() {
  dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed"
}

for pkg in "${REQUIRED_PKGS[@]}" "${OPTIONAL_PKGS[@]}"; do
  if is_installed "${pkg}"; then
    echo "    [已安裝] ${pkg}（略過）"
  else
    MISSING_PKGS+=("${pkg}")
  fi
done

if [[ ${#MISSING_PKGS[@]} -gt 0 ]]; then
  echo "    更新套件索引 (apt-get update)..."
  sudo apt-get update

  INSTALL_LIST=()
  for pkg in "${MISSING_PKGS[@]}"; do
    if apt-cache show "${pkg}" >/dev/null 2>&1; then
      INSTALL_LIST+=("${pkg}")
    elif [[ "${pkg}" == "rime-data-quick" ]]; then
      echo "    [略過] apt 套件庫無 ${pkg}；本專案 config/ 已內含 quick5.schema.yaml 與 ms_quick.dict.yaml。"
    else
      echo "錯誤：apt 套件庫找不到必要套件 ${pkg}" >&2
      exit 1
    fi
  done

  if [[ ${#INSTALL_LIST[@]} -gt 0 ]]; then
    echo "    安裝套件：${INSTALL_LIST[*]}"
    sudo apt-get install -y "${INSTALL_LIST[@]}"
  fi
fi

echo "==> [2/4] 備份既有 Rime 設定..."
if [[ -e "${RIME_DIR}" ]]; then
  cp -a "${RIME_DIR}" "${BACKUP_DIR}"
  echo "    已備份至：${BACKUP_DIR}"
else
  echo "    未發現既有 ${RIME_DIR}，略過備份。"
fi

echo "==> [3/4] 部署設定檔至 ${RIME_DIR}..."
mkdir -p "${RIME_DIR}"
cp -a "${CONFIG_DIR}/." "${RIME_DIR}/"

echo "==> [4/4] 清除舊編譯快取、重新編譯並重啟 IBus..."
rm -rf "${RIME_DIR}/build"
if command -v rime_deployer >/dev/null 2>&1 && [[ -d "${SHARED_RIME_DATA}" ]]; then
  rime_deployer --build "${RIME_DIR}" "${SHARED_RIME_DATA}"
  echo "    已完成 rime_deployer 預編譯。"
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
部署完成！請依以下步驟啟用「微軟速成模式」：

1. 開啟 Ubuntu「設定 (Settings)」→「鍵盤 (Keyboard)」→「輸入來源 (Input Sources)」。
2. 點選「+」新增輸入來源 →「中文 (Chinese)」→ 選擇「中文（Rime） / Chinese (Rime)」。
3. 切換到 Rime 輸入法後，按下 Ctrl + ` 或 F4 開啟方案選單。
4. 選擇「微軟速成模式」（預設已排在首位），即可開始使用！
   若剛啟動尚未生效，請在系統列 IBus 圖示按右鍵執行「部署 (Deploy)」或執行：ibus restart
============================================================
EOF
