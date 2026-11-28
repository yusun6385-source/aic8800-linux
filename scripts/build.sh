#!/bin/bash
# AIC8800D80 PCIe WiFi 驱动构建脚本
# 用法: sudo ./build.sh [install|uninstall|deps]
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(dirname "$SCRIPT_DIR")"
SRC="$REPO_DIR/src"
FW="$REPO_DIR/firmware/aic8800D80"
MOD_NAME="aic8800D80_fdrv"
KVER="$(uname -r)"

need_root() {
  [ "$(id -u)" = "0" ] || { echo "需要 root: sudo $0 $*"; exit 1; }
}

deps() {
  echo "安装构建依赖..."
  apt-get update -qq
  DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
    build-essential dkms linux-headers-"$KVER" wpasupplicant iw
}

check_headers() {
  [ -e "/lib/modules/$KVER/build" ] || {
    echo "错误: 缺少内核头文件 /lib/modules/$KVER/build"
    echo "请先运行: sudo $0 deps"
    exit 1
  }
}

build() {
  need_root build
  check_headers
  echo "构建 $MOD_NAME (内核 $KVER)..."
  make -C "$SRC" -j"$(nproc)"
  ls -lh "$SRC/$MOD_NAME.ko"
}

install_mod() {
  need_root install
  check_headers
  [ -f "$SRC/$MOD_NAME.ko" ] || build

  echo "安装固件到 /lib/firmware/aic8800D80/"
  mkdir -p /lib/firmware/aic8800D80
  cp -f "$FW"/* /lib/firmware/aic8800D80/

  echo "安装模块"
  make -C "$SRC" install
  depmod -a "$KVER"

  echo "配置开机自动加载"
  echo "$MOD_NAME" > /etc/modules-load.d/aic8800.conf

  echo "加载模块"
  modprobe "$MOD_NAME" 2>/dev/null || insmod "$SRC/$MOD_NAME.ko"

  sleep 2
  if ip link show | grep -qi wlp; then
    echo "✅ 成功: $(ip -brief link | grep -i wlp)"
  else
    echo "⚠ 模块已加载但未见无线接口，检查 dmesg:"
    dmesg | tail -20
  fi
}

uninstall_mod() {
  need_root uninstall
  modprobe -r "$MOD_NAME" 2>/dev/null || true
  rm -f "/lib/modules/$KVER/kernel/drivers/net/wireless/aic8800D80/$MOD_NAME.ko"
  rm -rf /lib/firmware/aic8800D80
  rm -f /etc/modules-load.d/aic8800.conf
  depmod -a "$KVER"
  make -C "$SRC" clean 2>/dev/null || true
  echo "已卸载"
}

case "${1:-build}" in
  deps)      need_root deps ;;
  build)     build ;;
  install)   install_mod ;;
  uninstall) uninstall_mod ;;
  *) echo "用法: $0 {deps|build|install|uninstall}"; exit 1 ;;
esac
