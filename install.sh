#!/usr/bin/env bash
# Rivermooter-Hold 装机脚本：在一台干净的 Ubuntu（22.04 / 24.04）或 Debian 12 上
# 装好 bot 沙箱要用的东西：Python（带常用库）、Rust、Node.js 和常用命令行工具。
#
# 用 root 跑：
#   sudo bash install.sh
#
# 可调的环境变量：
#   HOLD_NODE_MAJOR=22      Node.js 大版本
#   HOLD_RUST=1             装 Rust（stable，minimal 加 rustfmt、clippy）
#   HOLD_PY_PACKAGES=...    覆盖默认的 Python 库列表（空格分开）
#   HOLD_CJK_FONTS=1        装中日韩字体（画图时中文不乱码），约 100 MB
#   HOLD_USER=hold          建一个普通用户给 bot 用；设为空则不建
#   HOLD_WORKDIR=/workspace bot 的工作目录
#
# 装完后：
#   python3、pip、uv          python3 是 /opt/hold/venv 里的，常用库已装好，可以直接 pip install
#   cargo、rustc、rustup      工具链在 /opt/hold/rust，每个用户的下载缓存在自己的 ~/.cargo
#   node、npm、npx            在 /opt/hold/node
# 都在 /usr/local/bin 里放了入口，docker exec 和不读 profile 的环境也能直接用。
set -euo pipefail

NODE_MAJOR="${HOLD_NODE_MAJOR:-22}"
WITH_RUST="${HOLD_RUST:-1}"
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
  x86_64) NODE_ARCH=x64 ;;
  aarch64 | arm64) NODE_ARCH=arm64 ;;
  *) echo "不支持的架构：$(uname -m)" >&2; exit 1 ;;
esac

export DEBIAN_FRONTEND=noninteractive
mkdir -p "$PREFIX"

# ---------- 系统包 ----------
log "安装系统包"
apt-get update -q
pkgs=(
  ca-certificates curl wget git openssh-client gnupg
  build-essential pkg-config libssl-dev cmake
  python3 python3-venv python3-dev
  jq ripgrep fd-find sqlite3 file less tree procps psmisc lsof
  zip unzip xz-utils bzip2 zstd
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

# ---------- 环境变量 ----------
cat >/etc/profile.d/hold.sh <<EOF2
export LANG=C.UTF-8
export RUSTUP_HOME="$PREFIX/rust/rustup"
export PATH="/usr/local/bin:\$HOME/.cargo/bin:\$PATH"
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

# ---------- 清理 ----------
apt-get clean
rm -rf /var/lib/apt/lists/* /root/.cache

log "装好了，版本如下："
bash "$(dirname "$0")/check.sh" 2>/dev/null || true
