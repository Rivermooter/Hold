#!/usr/bin/env bash
# Rivermooter-Hold 装机脚本：在一台干净的 Ubuntu（22.04 / 24.04）或 Debian（12 / 13）上
# 装好 bot 沙箱要用的东西：Python（带常用库）、Rust、Go、Node.js（带 pnpm）、
# C/C++ 编译工具、ffmpeg、无头浏览器和常用命令行工具，最后写一份环境说明
# /etc/hold/AGENTS.md，Warden 启动时会读进系统提示词。
#
# 用 root 跑：
#   sudo bash install.sh
#
# 可调的环境变量：
#   HOLD_NODE_MAJOR=22      Node.js 大版本
#   HOLD_RUST=1             装 Rust（stable，minimal 加 rustfmt、clippy）
#   HOLD_GO=1               装 Go（最新稳定版）；HOLD_GO_VERSION=1.27.5 指定版本
#   HOLD_BROWSER=1          装无头浏览器（Chrome Headless Shell + Playwright）
#   HOLD_PY_PACKAGES=...    覆盖默认的 Python 库列表（空格分开）
#   HOLD_CJK_FONTS=1        装中日韩字体（画图、截图时中文不乱码），约 100 MB
#   HOLD_USER=hold          建一个普通用户给 bot 用；设为空则不建
#   HOLD_WORKDIR=/workspace bot 的工作目录
#
# 装完后：
#   python3、pip、uv          python3 是 /opt/hold/venv 里的，常用库已装好，可以直接 pip install
#   cargo、rustc、rustup      工具链在 /opt/hold/rust，每个用户的下载缓存在自己的 ~/.cargo
#   go、gofmt                 在 /opt/hold/go，GOPATH 是各自的 ~/go
#   node、npm、npx、pnpm      在 /opt/hold/node
#   chrome-headless-shell     无头浏览器，Python 里 playwright 直接能用
# 都在 /usr/local/bin 里放了入口，docker exec 和不读 profile 的环境也能直接用。
set -euo pipefail

NODE_MAJOR="${HOLD_NODE_MAJOR:-22}"
WITH_RUST="${HOLD_RUST:-1}"
WITH_GO="${HOLD_GO:-1}"
GO_VERSION="${HOLD_GO_VERSION:-}"
WITH_BROWSER="${HOLD_BROWSER:-1}"
WITH_CJK="${HOLD_CJK_FONTS:-1}"
HOLD_USER="${HOLD_USER-hold}"
WORKDIR="${HOLD_WORKDIR:-/workspace}"
PY_PACKAGES="${HOLD_PY_PACKAGES:-numpy pandas matplotlib scipy requests httpx beautifulsoup4 lxml pillow openpyxl python-docx python-pptx pypdf pyyaml rich tabulate sympy}"
PREFIX=/opt/hold

log() { printf '\033[1;35m[hold]\033[0m %s\n' "$*"; }

if [[ $EUID -ne 0 ]]; then
  echo "请用 root 运行：sudo bash $0" >&2
  exit 1
fi

case "$(uname -m)" in
  x86_64) NODE_ARCH=x64 GO_ARCH=amd64 ;;
  aarch64 | arm64) NODE_ARCH=arm64 GO_ARCH=arm64 ;;
  *) echo "不支持的架构：$(uname -m)" >&2; exit 1 ;;
esac

export DEBIAN_FRONTEND=noninteractive
mkdir -p "$PREFIX"

# ---------- 系统包 ----------
log "安装系统包"
apt-get update -q
pkgs=(
  ca-certificates curl wget git openssh-client gnupg
  build-essential pkg-config libssl-dev cmake ninja-build gdb autoconf automake libtool
  python3 python3-venv python3-dev
  jq ripgrep fd-find sqlite3 file less tree procps psmisc lsof
  zip unzip xz-utils bzip2 zstd ffmpeg
  coreutils findutils sed gawk grep diffutils patch
  locales tzdata
)
if [[ "$WITH_CJK" == 1 ]]; then pkgs+=(fonts-noto-cjk fontconfig); fi
apt-get install -y -q --no-install-recommends "${pkgs[@]}"
# Debian 系把 fd 叫 fdfind
if command -v fdfind >/dev/null && ! command -v fd >/dev/null; then ln -sf "$(command -v fdfind)" /usr/local/bin/fd; fi
sed -i 's/^# *\(en_US.UTF-8\)/\1/;s/^# *\(zh_CN.UTF-8\)/\1/' /etc/locale.gen && locale-gen >/dev/null

# ---------- Python ----------
log "安装 uv 和 Python 环境"
if ! [[ -x "$PREFIX/venv/bin/python3" ]]; then
  python3 -m venv "$PREFIX/venv"
fi
"$PREFIX/venv/bin/pip" install -q --upgrade pip uv
log "安装 Python 库：$PY_PACKAGES"
# shellcheck disable=SC2086
"$PREFIX/venv/bin/uv" pip install -q --python "$PREFIX/venv/bin/python3" $PY_PACKAGES
# 用小脚本而不是软链接：python 要从 venv 的路径启动才认得这个环境
for b in python python3 pip pip3 uv uvx; do
  if [[ -e "$PREFIX/venv/bin/$b" ]]; then
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$PREFIX/venv/bin/$b" >"/usr/local/bin/$b"
    chmod 755 "/usr/local/bin/$b"
  fi
done
# 让任何用户都能往这个环境里 pip install
chmod -R a+rwX "$PREFIX/venv"

# ---------- Node.js ----------
log "安装 Node.js $NODE_MAJOR"
base="https://nodejs.org/dist/latest-v${NODE_MAJOR}.x"
tmp="$(mktemp -d)"
curl -fsSL "$base/SHASUMS256.txt" -o "$tmp/SHASUMS256.txt"
tarball="$(grep -oE "node-v[0-9.]+-linux-${NODE_ARCH}\.tar\.xz" "$tmp/SHASUMS256.txt" | head -n1)"
[[ -n "$tarball" ]] || { echo "找不到 Node.js 的安装包" >&2; exit 1; }
curl -fsSL "$base/$tarball" -o "$tmp/$tarball"
(cd "$tmp" && grep " $tarball\$" SHASUMS256.txt | sha256sum -c - >/dev/null)
rm -rf "$PREFIX/node" && mkdir -p "$PREFIX/node"
tar -xJf "$tmp/$tarball" -C "$PREFIX/node" --strip-components=1
rm -rf "$tmp"
for b in node npm npx corepack; do ln -sf "$PREFIX/node/bin/$b" "/usr/local/bin/$b"; done
log "安装 pnpm"
"$PREFIX/node/bin/npm" install -g --no-fund --no-audit --loglevel=error pnpm
for b in pnpm pnpx; do
  if [[ -e "$PREFIX/node/bin/$b" ]]; then ln -sf "$PREFIX/node/bin/$b" "/usr/local/bin/$b"; fi
done
chmod -R a+rwX "$PREFIX/node/lib/node_modules"   # 允许 npm install -g

# ---------- Rust ----------
if [[ "$WITH_RUST" == 1 ]]; then
  log "安装 Rust"
  export RUSTUP_HOME="$PREFIX/rust/rustup" CARGO_HOME="$PREFIX/rust/cargo"
  if ! [[ -x "$CARGO_HOME/bin/rustup" ]]; then
    case "$NODE_ARCH" in x64) triple=x86_64-unknown-linux-gnu ;; arm64) triple=aarch64-unknown-linux-gnu ;; esac
    url="https://static.rust-lang.org/rustup/dist/$triple/rustup-init"
    tmp="$(mktemp -d)"
    curl --proto '=https' --tlsv1.2 -fsSL "$url" -o "$tmp/rustup-init"
    curl --proto '=https' --tlsv1.2 -fsSL "$url.sha256" -o "$tmp/rustup-init.sha256"
    (cd "$tmp" && echo "$(cut -d' ' -f1 rustup-init.sha256)  rustup-init" | sha256sum -c - >/dev/null)
    chmod +x "$tmp/rustup-init"
    "$tmp/rustup-init" -y --no-modify-path --profile minimal --default-toolchain stable -c rustfmt -c clippy
    rm -rf "$tmp"
  fi
  chmod -R a+rwX "$PREFIX/rust"
  # 入口脚本：工具链共用，下载缓存放在各自的 ~/.cargo
  for b in "$CARGO_HOME"/bin/*; do
    name="$(basename "$b")"
    cat >"/usr/local/bin/$name" <<WRAP
#!/bin/sh
export RUSTUP_HOME="$RUSTUP_HOME"
exec "$CARGO_HOME/bin/$name" "\$@"
WRAP
    chmod 755 "/usr/local/bin/$name"
  done
fi

# ---------- Go ----------
# 先从 go.dev 下载并校验 SHA-256；go.dev 连不上时改从 Go 模块代理取同一个版本的工具链，
# 用 sum.golang.org 的校验和核对（Go 自己切换工具链时也是这么取的）。
go_from_godev() {
  local tmp="$1" info ver file sha
  info="$(curl -fsSL --max-time 30 'https://go.dev/dl/?mode=json')" || return 1
  read -r ver file sha < <(GO_WANT="$GO_VERSION" GO_ARCH="$GO_ARCH" /usr/bin/python3 -c '
import json, os, sys
want, arch = os.environ["GO_WANT"], os.environ["GO_ARCH"]
for r in json.load(sys.stdin):
    if want and r["version"] != "go" + want:
        continue
    for f in r["files"]:
        if f["os"] == "linux" and f["arch"] == arch and f["kind"] == "archive":
            print(r["version"], f["filename"], f["sha256"]); sys.exit(0)
sys.exit(1)' <<<"$info") || return 1
  curl -fsSL "https://dl.google.com/go/$file" -o "$tmp/$file" || return 1
  echo "$sha  $tmp/$file" | sha256sum -c - >/dev/null || return 1
  mkdir -p "$tmp/out" && tar -xzf "$tmp/$file" -C "$tmp/out" && mv "$tmp/out/go" "$tmp/go"
}
go_from_proxy() {
  local tmp="$1" ver mod="golang.org/toolchain" sum
  if [[ -n "$GO_VERSION" ]]; then
    ver="v0.0.1-go$GO_VERSION.linux-$GO_ARCH"
  else
    ver="$(curl -fsSL "https://proxy.golang.org/$mod/@v/list" | grep -E "^v0\.0\.1-go1\.[0-9]+(\.[0-9]+)?\.linux-$GO_ARCH\$" | sort -V | tail -n1)"
  fi
  [[ -n "$ver" ]] || return 1
  curl -fsSL "https://proxy.golang.org/$mod/@v/$ver.zip" -o "$tmp/go.zip" || return 1
  sum="$(curl -fsSL "https://sum.golang.org/lookup/$mod@$ver" | awk -v m="$mod" -v v="$ver" '$1==m && $2==v {print $3}')"
  [[ -n "$sum" ]] || return 1
  # 按 Go 的 dirhash（h1）算一遍 zip 的校验和
  /usr/bin/python3 - "$tmp/go.zip" "$sum" <<'PY' || return 1
import base64, hashlib, sys, zipfile
z = zipfile.ZipFile(sys.argv[1])
lines = "".join("%s  %s\n" % (hashlib.sha256(z.read(n)).hexdigest(), n)
                for n in sorted(i.filename for i in z.infolist() if not i.is_dir()))
got = "h1:" + base64.b64encode(hashlib.sha256(lines.encode()).digest()).decode()
sys.exit(0 if got == sys.argv[2] else "Go 工具链的校验和对不上")
PY
  mkdir -p "$tmp/out" && unzip -q "$tmp/go.zip" -d "$tmp/out" || return 1
  mv "$tmp/out/$mod@$ver" "$tmp/go"
  chmod +x "$tmp/go/bin/"* "$tmp/go/pkg/tool/"*/* 2>/dev/null || true
}
if [[ "$WITH_GO" == 1 ]]; then
  log "安装 Go ${GO_VERSION:-（最新稳定版）}"
  tmp="$(mktemp -d)"
  if go_from_godev "$tmp"; then :; else
    log "go.dev 下载不了，改从 Go 模块代理取"
    rm -rf "$tmp" && tmp="$(mktemp -d)"
    go_from_proxy "$tmp" || { echo "Go 安装失败" >&2; exit 1; }
  fi
  rm -rf "$PREFIX/go" && mv "$tmp/go" "$PREFIX/go"
  rm -rf "$tmp"
  for b in go gofmt; do ln -sf "$PREFIX/go/bin/$b" "/usr/local/bin/$b"; done
fi

# ---------- 无头浏览器 ----------
# 用 Chrome for Testing 的 chrome-headless-shell：和 Chrome 同一个内核，只留无头模式，
# 比完整的 Chrome 小。Python 里的 Playwright 直接能用；Node.js、Go
# （chromedp、rod）用 HOLD_CHROME 指向的路径启动它。
if [[ "$WITH_BROWSER" == 1 ]]; then
  log "安装无头浏览器"
  export PLAYWRIGHT_BROWSERS_PATH="$PREFIX/ms-playwright"
  "$PREFIX/venv/bin/uv" pip install -q --python "$PREFIX/venv/bin/python3" playwright
  "$PREFIX/venv/bin/playwright" install-deps chromium-headless-shell >/dev/null
  if ! "$PREFIX/venv/bin/playwright" install --only-shell chromium >/dev/null 2>&1; then
    # Playwright 的下载站连不上时，从 Chrome for Testing 的官方存储取同一个版本
    [[ "$NODE_ARCH" == x64 ]] || { echo "无头浏览器下载失败" >&2; exit 1; }
    log "Playwright 的下载站连不上，改从 Chrome for Testing 下载"
    read -r rev ver < <("$PREFIX/venv/bin/python3" -c '
import json, os, playwright
p = os.path.join(os.path.dirname(playwright.__file__), "driver/package/browsers.json")
b = next(b for b in json.load(open(p))["browsers"] if b["name"] == "chromium-headless-shell")
print(b["revision"], b["browserVersion"])')
    dir="$PLAYWRIGHT_BROWSERS_PATH/chromium_headless_shell-$rev"
    tmp="$(mktemp -d)"
    curl -fsSL "https://storage.googleapis.com/chrome-for-testing-public/$ver/linux64/chrome-headless-shell-linux64.zip" -o "$tmp/shell.zip"
    rm -rf "$dir" && mkdir -p "$dir"
    unzip -q "$tmp/shell.zip" -d "$dir"
    touch "$dir/INSTALLATION_COMPLETE"
    rm -rf "$tmp"
  fi
  chrome="$(ls -d "$PLAYWRIGHT_BROWSERS_PATH"/chromium_headless_shell-*/chrome-headless-shell-*/chrome-headless-shell | sort -V | tail -n1)"
  [[ -x "$chrome" ]] || { echo "找不到 chrome-headless-shell" >&2; exit 1; }
  ln -sf "$chrome" /usr/local/bin/chrome-headless-shell
  chmod -R a+rX "$PLAYWRIGHT_BROWSERS_PATH"
fi

# ---------- 环境变量 ----------
cat >/etc/profile.d/hold.sh <<EOF2
export LANG=C.UTF-8
export RUSTUP_HOME="$PREFIX/rust/rustup"
export PLAYWRIGHT_BROWSERS_PATH="$PREFIX/ms-playwright"
export HOLD_CHROME=/usr/local/bin/chrome-headless-shell
export PNPM_HOME="\$HOME/.local/share/pnpm"
export PATH="/usr/local/bin:\$HOME/.cargo/bin:\$HOME/go/bin:\$PNPM_HOME:\$PATH"
export PIP_DISABLE_PIP_VERSION_CHECK=1
EOF2

# ---------- 用户和工作目录 ----------
mkdir -p "$WORKDIR"
if [[ -n "$HOLD_USER" ]]; then
  if ! id "$HOLD_USER" >/dev/null 2>&1; then
    useradd -m -s /bin/bash "$HOLD_USER"
  fi
  chown "$HOLD_USER:$HOLD_USER" "$WORKDIR"
else
  chmod 1777 "$WORKDIR"
fi

# ---------- 环境说明 ----------
# 给 agent 看的说明，Warden 启动时读进系统提示词。版本号按实际装上的写。
ver_of() { "$@" 2>/dev/null | head -n1 || true; }
mkdir -p /etc/hold
{
  echo "# 沙箱环境说明"
  echo
  echo "这是 Rivermooter-Hold 沙箱，系统是 $(. /etc/os-release && echo "$PRETTY_NAME")（$(uname -m)），装机时间 $(date -u +%Y-%m-%d)。"
  echo "工作目录是 $WORKDIR，产出的文件放这里。可以联网的话，缺什么可以自己装（pip、npm、cargo、go install 都不需要 root）。"
  echo
  echo "## 语言和工具"
  echo
  echo "- Python：$(ver_of "$PREFIX/venv/bin/python3" --version)，虚拟环境 $PREFIX/venv 已激活（python3、pip、uv 都指向它）。已装：$PY_PACKAGES"
  if [[ "$WITH_BROWSER" == 1 ]]; then echo "  另装了 playwright。"; fi
  if [[ -x "$PREFIX/node/bin/node" ]]; then
    echo "- Node.js：$(ver_of "$PREFIX/node/bin/node" --version)，npm $(ver_of "$PREFIX/node/bin/npm" --version)，pnpm $(ver_of "$PREFIX/node/bin/pnpm" --version)。"
  fi
  if [[ "$WITH_GO" == 1 ]]; then echo "- Go：$(ver_of "$PREFIX/go/bin/go" version | awk '{print $3}')，GOPATH 是 ~/go。"; fi
  if [[ "$WITH_RUST" == 1 ]]; then echo "- Rust：$(ver_of "$PREFIX/rust/cargo/bin/rustc" --version | awk '{print $2}')（cargo、rustfmt、clippy）。"; fi
  echo "- C/C++：gcc/g++ $(gcc -dumpfullversion 2>/dev/null)、make、cmake、ninja、gdb、autoconf/automake/libtool、pkg-config。"
  echo "- 音视频：$(ver_of ffmpeg -version | awk '{print $1, $3}')（ffprobe 也有）。"
  echo "- 命令行：git、curl、wget、jq、rg（ripgrep）、fd、sqlite3、zip/unzip、xz、zstd、tree、lsof、file。"
  echo
  if [[ "$WITH_BROWSER" == 1 ]]; then
    echo "## 无头浏览器"
    echo
    echo "装的是 chrome-headless-shell $(ver_of /usr/local/bin/chrome-headless-shell --version | awk '{print $NF}')，路径在环境变量 HOLD_CHROME 里。"
    echo "- Python：\`from playwright.sync_api import sync_playwright\`，\`p.chromium.launch()\` 就能用，不用另外下载浏览器。"
    echo "- Node.js：\`pnpm add playwright-core\`，启动时传 \`executablePath: process.env.HOLD_CHROME\`。"
    echo "- Go：chromedp 在默认选项后加 \`chromedp.ExecPath(os.Getenv(\"HOLD_CHROME\"))\` 和 \`chromedp.NoSandbox\`；rod 用 \`launcher.New().Bin(os.Getenv(\"HOLD_CHROME\")).NoSandbox(true)\`。"
    echo "- 命令行截图：\`chrome-headless-shell --no-sandbox --screenshot=out.png --window-size=1280,800 https://example.com\`。"
    echo "- 在容器里直接启动它要加 \`--no-sandbox\`，不然会崩；Playwright 会自己加。"
    if [[ "$WITH_CJK" == 1 ]]; then echo "- 装了中日韩字体，截图里的中文能正常显示。"; fi
    echo
  fi
  echo "## 注意"
  echo
  echo "- 你在沙箱里，看不到 bot 所在的机器。命令有超时，长时间运行的任务放后台并把输出写到文件。"
  echo "- 要发给用户的图片、文件，先写到工作目录里。"
} >/etc/hold/AGENTS.md
chmod 644 /etc/hold/AGENTS.md

# ---------- 清理 ----------
apt-get clean
rm -rf /var/lib/apt/lists/* /root/.cache

log "装好了，版本如下："
bash "$(dirname "$0")/check.sh" 2>/dev/null || true
