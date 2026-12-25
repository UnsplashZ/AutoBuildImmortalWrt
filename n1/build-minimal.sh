#!/bin/bash
# Minimal ImmortalWrt rootfs build for Phicomm N1 (armsr/armv8).
# Base profile defaults already contain LuCI, firewall4, dnsmasq-full, dropbear, opkg, etc.
set -euo pipefail

WORKDIR="/home/build/immortalwrt"
PROFILE="${PROFILE:-generic}"
ROOTFS_PARTSIZE="${ROOTFS_PARTSIZE:-1024}"
TAILSCALE_VERSION="${TAILSCALE_VERSION:-latest}"

echo "[n1-minimal] Building rootfs for profile: ${PROFILE}"

PACKAGES=""
# Basic remote access
PACKAGES="$PACKAGES curl openssh-sftp-server"
# Chinese translations for the base LuCI pages (firewall and package-manager are separate packages)
PACKAGES="$PACKAGES luci-i18n-base-zh-cn luci-i18n-firewall-zh-cn luci-i18n-package-manager-zh-cn"
# Required by flippy's first_run.sh / openwrt-install-amlogic when installing to eMMC
PACKAGES="$PACKAGES bash btrfs-progs dosfstools fdisk parted pv lsblk uuidgen"
# Required by flippy's N1 helper scripts (balethirq.pl / fixcpufreq.pl / find_macaddr.pl)
PACKAGES="$PACKAGES perl perlbase-base perlbase-file perlbase-time perlbase-utf8 perlbase-xsloader"
# rpcd ucode plugin used by the Tailscale community UI (and pulled by luci-app-amlogic)
PACKAGES="$PACKAGES rpcd-mod-ucode"
# Tailscale: official package (init/config; binaries are replaced with the latest release below)
# + community LuCI frontend
PACKAGES="$PACKAGES tailscale luci-app-tailscale-community luci-i18n-tailscale-community-zh-cn"
# momo: sing-box transparent proxy
PACKAGES="$PACKAGES momo luci-app-momo luci-i18n-momo-zh-cn"
# Amlogic Box GUI (eMMC install / backup / kernel management)
PACKAGES="$PACKAGES luci-app-amlogic luci-i18n-amlogic-zh-cn"

cd "${WORKDIR}"
mkdir -p packages

# 1) Extra LuCI packages from wukongdaily/store (not in the official 24.10 LuCI feed):
#    - luci-app-tailscale-community: the old luci-app-tailscale ships /etc/config/tailscale and
#      /etc/init.d/tailscale, which conflict with the official tailscale package in 24.10.7.
#    - luci-app-amlogic: Amlogic Box GUI for eMMC install, backup and kernel management.
echo "[n1-minimal] Fetching Tailscale community UI and luci-app-amlogic..."
rm -rf /tmp/wukong-store
git clone -q --depth=1 --filter=blob:none --sparse https://github.com/wukongdaily/store.git /tmp/wukong-store
git -C /tmp/wukong-store sparse-checkout set run/arm64/tailscale-community run/arm64/luci-app-amlogic
cp -v /tmp/wukong-store/run/arm64/tailscale-community/*.ipk packages/
cp -v /tmp/wukong-store/run/arm64/luci-app-amlogic/*.ipk packages/

# 2) momo packages from the official momo feed for 24.10 / aarch64_generic.
MOMO_FEED="https://momomomo.pages.dev/openwrt-24.10/aarch64_generic/momo"
MOMO_INDEX="$(curl -fsSL "${MOMO_FEED}/Packages")"
for pkg in momo luci-app-momo luci-i18n-momo-zh-cn; do
  fname="$(printf '%s\n' "${MOMO_INDEX}" | awk -v p="${pkg}" '
    $1 == "Package:" && $2 == p { found = 1 }
    found && $1 == "Filename:" { print $2; exit }
    found && /^$/ { found = 0 }
  ')"
  if [ -z "${fname}" ]; then
    echo "[n1-minimal] ERROR: package ${pkg} not found in momo feed"
    exit 1
  fi
  echo "[n1-minimal] Downloading ${fname}"
  curl -fsSL -o "packages/${fname}" "${MOMO_FEED}/${fname}"
done

echo "[n1-minimal] Packages to install:"
echo "${PACKAGES}"

# 3) Latest Tailscale static binaries. The official 24.10.7 package only provides 1.80.3;
#    keep its init/config files and overlay the current upstream release binaries.
if [ "${TAILSCALE_VERSION}" = "latest" ]; then
  TAILSCALE_VERSION="$(curl -fsSL --retry 3 --retry-delay 5 'https://pkgs.tailscale.com/stable/?mode=json' \
    | grep -oE '"TarballsVersion"[[:space:]]*:[[:space:]]*"[0-9.]+"' | head -n1 \
    | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)"
fi
if ! [[ "${TAILSCALE_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "[n1-minimal] ERROR: invalid Tailscale version: ${TAILSCALE_VERSION:-<empty>}"
  exit 1
fi
echo "[n1-minimal] Tailscale version: ${TAILSCALE_VERSION}"

TAILSCALE_TARBALL="tailscale_${TAILSCALE_VERSION}_arm64.tgz"
TAILSCALE_TMP="/tmp/tailscale-pkg"
rm -rf "${TAILSCALE_TMP}"
mkdir -p "${TAILSCALE_TMP}"
curl -fsSL --retry 3 --retry-delay 5 \
  -o "/tmp/${TAILSCALE_TARBALL}" \
  "https://pkgs.tailscale.com/stable/${TAILSCALE_TARBALL}"
tar -xzf "/tmp/${TAILSCALE_TARBALL}" -C "${TAILSCALE_TMP}"
TAILSCALE_BIN_DIR="${TAILSCALE_TMP}/tailscale_${TAILSCALE_VERSION}_arm64"
if [ ! -x "${TAILSCALE_BIN_DIR}/tailscale" ] || [ ! -x "${TAILSCALE_BIN_DIR}/tailscaled" ]; then
  echo "[n1-minimal] ERROR: unexpected Tailscale archive layout"
  exit 1
fi
mkdir -p files/usr/sbin
install -m 0755 "${TAILSCALE_BIN_DIR}/tailscale" files/usr/sbin/tailscale
install -m 0755 "${TAILSCALE_BIN_DIR}/tailscaled" files/usr/sbin/tailscaled

# momo manages its own sing-box process; disable the official sing-box service
# (its default config starts an unnecessary shadowsocks inbound on port 8080).
make image PROFILE="${PROFILE}" PACKAGES="${PACKAGES}" FILES="${WORKDIR}/files" \
  DISABLED_SERVICES="sing-box" ROOTFS_PARTSIZE="${ROOTFS_PARTSIZE}"

if [ ! -d "${WORKDIR}/bin/targets/armsr/armv8" ]; then
  echo "[n1-minimal] ERROR: expected output directory not found"
  exit 1
fi

echo "[n1-minimal] Build completed successfully."
