#!/usr/bin/env bash
# 检查 Hold 装好的工具都能用。装完后、拍快照前跑一下。
set -u
fail=0
check() {
  local name="$1"; shift
  if out="$("$@" 2>&1)"; then
    printf '  %-8s %s\n' "$name" "$(echo "$out" | head -n1)"
  else
    printf '  %-8s 失败：%s\n' "$name" "$(echo "$out" | head -n1)"
    fail=1
  fi
}
check python python3 --version
check pip    python3 -m pip --version
check uv     uv --version
check numpy  python3 -c "import numpy, pandas, matplotlib; print('numpy', numpy.__version__, 'pandas', pandas.__version__)"
check node   node --version
check npm    npm --version
check pnpm   pnpm --version
if command -v cargo >/dev/null; then
  check rustc rustc --version
  check cargo cargo --version
  tmp="$(mktemp -d)"
  check build  bash -c "cd '$tmp' && printf 'fn main(){println!(\"ok\");}' > m.rs && rustc -O m.rs -o m 2>&1 && ./m"
  rm -rf "$tmp"
fi
if command -v go >/dev/null; then
  check go    go version
  tmp="$(mktemp -d)"
  check gobuild bash -c "cd '$tmp' && export GOPATH='$tmp/gopath' GOCACHE='$tmp/cache' GOFLAGS=-mod=mod GOTOOLCHAIN=local && printf 'package main\nimport \"fmt\"\nfunc main(){fmt.Println(\"ok\")}\n' > m.go && go run m.go"
  rm -rf "$tmp"
fi
tmp="$(mktemp -d)"
check g++    bash -c "cd '$tmp' && printf '#include <iostream>\nint main(){std::cout<<\"ok\"<<std::endl;}\n' > m.cpp && g++ -O2 m.cpp -o m && ./m"
rm -rf "$tmp"
check cmake  cmake --version
check ninja  ninja --version
check ffmpeg ffmpeg -version
check git    git --version
check rg     rg --version
check sqlite sqlite3 --version
check jq     jq --version
check gcc    gcc --version
check timeout timeout --version
if command -v chrome-headless-shell >/dev/null; then
  check chrome chrome-headless-shell --version
  tmp="$(mktemp -d)"
  check shot   bash -c "cd '$tmp' && python3 - <<'PY'
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
    b = p.chromium.launch()
    pg = b.new_page()
    pg.set_content('<h1 style=\"font-family:sans-serif\">你好 Hold</h1>')
    pg.screenshot(path='s.png')
    print('playwright 截图', pg.inner_text('h1'), len(open('s.png','rb').read()), 'bytes')
    b.close()
PY"
  rm -rf "$tmp"
fi
if [[ -f /etc/hold/AGENTS.md ]]; then check agents bash -c "wc -c < /etc/hold/AGENTS.md | xargs echo 环境说明字节数"; fi
exit "$fail"
