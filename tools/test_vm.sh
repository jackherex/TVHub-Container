#!/bin/bash
# 在 macOS 虚拟机上跑接收端测试（tests/test_receiver.sh）。需要先跑过一次 build_vm.sh（同步源码和依赖链接）。
# ⚠️ SSH 会话里登录钥匙串是锁着的（-25308），测试期间临时换成一个一次性钥匙串，结束后恢复原默认值并删除它。
set -euo pipefail
HOST=macos-tahoe
here="$(cd "$(dirname "$0")/.." && pwd)"
tgz="$(mktemp -u).tgz"
tar -C "$here" --exclude=.git --exclude=build --exclude='*.xcodeproj' -czf "$tgz" TVContainer tests ZSign
scp -q "$tgz" "$HOST:/tmp/atvtv-tests.tgz"; rm -f "$tgz"
ssh -o BatchMode=yes "$HOST" 'bash -s' <<'REMOTE'
set -euo pipefail
cd ~/dev/atv-manager-tv && tar -xzf /tmp/atvtv-tests.tgz
old_default="$(security default-keychain -d user | tr -d ' "')"
old_list="$(security list-keychains -d user | tr -d '"')"
kc="$HOME/Library/Keychains/atvtv-test.keychain-db"
restore() {
  security default-keychain -d user -s "$old_default"
  security list-keychains -d user -s $old_list
  security delete-keychain "$kc" 2>/dev/null || true
}
trap restore EXIT
security delete-keychain "$kc" 2>/dev/null || true
security create-keychain -p atvtv-test "$kc"
security set-keychain-settings "$kc"
security unlock-keychain -p atvtv-test "$kc"
security list-keychains -d user -s "$kc" $old_list
security default-keychain -d user -s "$kc"
bash tests/test_receiver.sh
REMOTE
