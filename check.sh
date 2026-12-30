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
if command -v cargo >/dev/null; then
  check rustc rustc --version
  check cargo cargo --version
  tmp="$(mktemp -d)"
  check build  bash -c "cd '$tmp' && printf 'fn main(){println!(\"ok\");}' > m.rs && rustc -O m.rs -o m 2>&1 && ./m"
  rm -rf "$tmp"
fi
check git    git --version
check rg     rg --version
check sqlite sqlite3 --version
check jq     jq --version
check gcc    gcc --version
check timeout timeout --version
exit "$fail"
