#!/bin/bash
# 在本机（Windows Git Bash）调用：把源码同步到 macOS 虚拟机，生成工程、编译未签名 IPA、拉回 build/。
# 用法：bash tools/build_vm.sh [Release|Debug]
set -euo pipefail
CONF="${1:-Release}"
HOST=macos-tahoe
REMOTE='~/dev/atv-manager-tv'
here="$(cd "$(dirname "$0")/.." && pwd)"
tgz="$(mktemp -u).tgz"
tar -C "$here" --exclude=.git --exclude=build --exclude='*.xcodeproj' -czf "$tgz" .
ssh -o BatchMode=yes "$HOST" "mkdir -p $REMOTE"
scp -q "$tgz" "$HOST:/tmp/atvtv.tgz"
rm -f "$tgz"
ssh -o BatchMode=yes "$HOST" "bash -s" <<REMOTE_SCRIPT
set -euo pipefail
export PATH="\$HOME/tools/xcodegen/bin:\$PATH"
cd $REMOTE
find . -mindepth 1 -maxdepth 1 ! -name build -exec rm -rf {} +
tar -xzf /tmp/atvtv.tgz
# 子模块（OpenSSL、litehook）在虚拟机上按锁定提交缓存于 ~/dev/atvtv-deps，这里链接进来。
for d in OpenSSL litehook; do rm -rf "\$d"; ln -s "\$HOME/dev/atvtv-deps/\$d" "\$d"; done
bash scripts/generate_project.sh >/dev/null
set -o pipefail
xcodebuild archive -project TVContainer.xcodeproj -scheme TVContainer \
  -destination 'generic/platform=tvOS' -sdk appletvos \
  -archivePath build/TVContainer.xcarchive -configuration $CONF \
  CODE_SIGNING_ALLOWED=NO > build/xcodebuild.log 2>&1 || { grep -E "error:|BUILD FAILED" build/xcodebuild.log | head -40; exit 1; }
rm -rf build/package build/*.ipa
bash .github/build_github.sh
REMOTE_SCRIPT
mkdir -p "$here/build"
scp -q "$HOST:$REMOTE/build/TVContainer.ipa" "$here/build/"
ls -l "$here/build/TVContainer.ipa"
