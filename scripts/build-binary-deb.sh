#!/bin/sh
set -eu

# Builds a precompiled binary .deb containing sinput.ko for one exact
# kernel release/arch, tied to whatever kernel headers KDIR points at.
# This does NOT build against the machine's own running kernel -- it
# builds against KDIR only, so KDIR must already match the target
# device's kernel release exactly. See docs/rpi-hil.md.
#
# Usage: ./scripts/build-binary-deb.sh <KDIR> [output-dir]
# Run from the repository root.

KDIR="${1:?usage: $0 <KDIR> [output-dir]}"
OUTDIR="${2:-.}"

PACKAGE_NAME="sinput"
PACKAGE_VERSION="$(grep '^PACKAGE_VERSION=' dkms.conf | cut -d'"' -f2)"
# Optional, e.g. -ubuntu26.04 (set by build-ubuntu-debs.sh): appended to
# Version: and the file name, so packages for the same kernel release
# name built for different distro releases (Ubuntu 24.04's HWE kernel and
# 26.04's own can share one) don't collide. Only '-', '.' and
# alphanumerics, so GitHub release asset names keep it as is.
VERSION_SUFFIX="${VERSION_SUFFIX:-}"
case "$VERSION_SUFFIX" in
*[!A-Za-z0-9.-]*)
	echo "error: VERSION_SUFFIX may only contain letters, digits, '.' and '-': $VERSION_SUFFIX" >&2
	exit 1
	;;
esac
DEB_VERSION="${PACKAGE_VERSION}${VERSION_SUFFIX}"
ARCH="$(dpkg --print-architecture)"
KERNEL_RELEASE="$(basename "$(dirname "$KDIR")")"

echo "Building ${PACKAGE_NAME} ${DEB_VERSION} for kernel ${KERNEL_RELEASE} (${ARCH})"

make KDIR="$KDIR" clean
make KDIR="$KDIR"

PKG="${PACKAGE_NAME}-modules-${KERNEL_RELEASE}"
WORKDIR="$(mktemp -d)"
DBGDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR" "$DBGDIR"' EXIT
chmod 0755 "$WORKDIR" "$DBGDIR"

MODDIR="$WORKDIR/lib/modules/${KERNEL_RELEASE}/extra"
mkdir -p "$MODDIR" "$WORKDIR/DEBIAN"
cp src/sinput.ko "$MODDIR/sinput.ko"

# Debug info goes in a separate ${PKG}-dbgsym package, the Debian way, and
# the module package gets the module without it. Kernels built with
# CONFIG_DEBUG_INFO (Ubuntu's) make kbuild compile every module built
# against their headers with full DWARF: sinput.ko comes out at about
# 2.4 MB, against about 65 KB without it. Raspberry Pi's kernels aren't, so
# there's nothing to split off and no -dbgsym package for them.
# src/sinput.ko itself is left alone, debug info and all.
#
# The debug file sits where gdb looks for it through the module's
# .gnu_debuglink (/usr/lib/debug + the module's own path) and is linked
# from /usr/lib/debug/.build-id/, where gdb and crash look it up by build ID.
HAVE_DBGSYM=false
BUILD_ID=""
if readelf -SW "$MODDIR/sinput.ko" | grep -qF ' .debug_info '; then
	HAVE_DBGSYM=true
	DBG_MODDIR="$DBGDIR/usr/lib/debug/lib/modules/${KERNEL_RELEASE}/extra"
	mkdir -p "$DBG_MODDIR" "$DBGDIR/DEBIAN"
	objcopy --only-keep-debug "$MODDIR/sinput.ko" "$DBG_MODDIR/sinput.ko.debug"
	chmod 0644 "$DBG_MODDIR/sinput.ko.debug"
	# --strip-debug, not --strip-unneeded: the module loader needs the
	# symbol table. It's what the kernel's own INSTALL_MOD_STRIP=1 does.
	strip --strip-debug "$MODDIR/sinput.ko"
	objcopy --add-gnu-debuglink="$DBG_MODDIR/sinput.ko.debug" "$MODDIR/sinput.ko"
	BUILD_ID="$(readelf -n "$MODDIR/sinput.ko" | sed -n 's/^ *Build ID: *\([0-9a-f]*\)$/\1/p')"
	if [ -n "$BUILD_ID" ]; then
		BUILD_ID_DIR="$DBGDIR/usr/lib/debug/.build-id/$(printf '%s' "$BUILD_ID" | cut -c1-2)"
		mkdir -p "$BUILD_ID_DIR"
		ln -s "../../lib/modules/${KERNEL_RELEASE}/extra/sinput.ko.debug" \
			"$BUILD_ID_DIR/$(printf '%s' "$BUILD_ID" | cut -c3-).debug"
	fi
fi

# Only the module itself lives in this package. Everything that isn't
# specific to one kernel (udev rule, claim helper, /etc/sinput/ids.conf)
# is in sinput-common (scripts/build-common-deb.sh), so packages for
# several kernel releases can be installed side by side -- e.g. the old
# and new kernel across a Raspberry Pi kernel upgrade.
#
# `>=`, not `=`: a module package for an older kernel built from an older
# release must keep working next to a newer sinput-common.
cat > "$WORKDIR/DEBIAN/control" <<CONTROLEOF
Package: ${PKG}
Version: ${DEB_VERSION}
Section: kernel
Priority: optional
Architecture: ${ARCH}
Depends: ${PACKAGE_NAME}-common (>= ${PACKAGE_VERSION})
Maintainer: LeeNX <clinton.lee.taylor@gmail.com>
Homepage: https://github.com/LeeNX/linux-hid-sinput
Description: Precompiled SInput HID kernel module for Linux ${KERNEL_RELEASE}
 Experimental out-of-tree SInput HID driver, precompiled for kernel
 release ${KERNEL_RELEASE} (${ARCH}) only. A vermagic mismatch makes
 insmod/modprobe refuse to load this on any other kernel build --
 install the source DKMS package instead if the target kernel differs.
CONTROLEOF

cat > "$WORKDIR/DEBIAN/postinst" <<POSTEOF
#!/bin/sh
set -e
depmod -a ${KERNEL_RELEASE}
# Re-run sinput-common's udev rule for already-connected devices, now that
# a module exists to bind them to.
udevadm trigger --subsystem-match=hid --action=add || true
POSTEOF
chmod 0755 "$WORKDIR/DEBIAN/postinst"

cat > "$WORKDIR/DEBIAN/postrm" <<POSTEOF
#!/bin/sh
set -e
# The kernel's own modules dir may already be gone if the kernel package
# was purged first; nothing left to index then.
if [ -d /lib/modules/${KERNEL_RELEASE} ]; then
	depmod -a ${KERNEL_RELEASE}
fi
POSTEOF
chmod 0755 "$WORKDIR/DEBIAN/postrm"

mkdir -p "$OUTDIR"
OUTFILE="${OUTDIR}/${PKG}_${DEB_VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$WORKDIR" "$OUTFILE"

echo "Built ${OUTFILE}"

$HAVE_DBGSYM || exit 0

# Same Version as the module package, and tied to it with `=`: debug info
# is only any use with the exact build it was split from.
cat > "$DBGDIR/DEBIAN/control" <<CONTROLEOF
Package: ${PKG}-dbgsym
Version: ${DEB_VERSION}
Section: debug
Priority: optional
Architecture: ${ARCH}
Depends: ${PKG} (= ${DEB_VERSION})
Auto-Built-Package: debug-symbols
${BUILD_ID:+Build-Ids: ${BUILD_ID}
}Maintainer: LeeNX <clinton.lee.taylor@gmail.com>
Homepage: https://github.com/LeeNX/linux-hid-sinput
Description: Debug symbols for ${PKG}
 Debug information for the precompiled SInput HID kernel module for Linux
 ${KERNEL_RELEASE} (${ARCH}), split off from the module in
 ${PKG}.
 Only needed to track down a problem in the module, e.g. to turn the
 addresses in a kernel oops into source lines with gdb or crash.
CONTROLEOF

DBGFILE="${OUTDIR}/${PKG}-dbgsym_${DEB_VERSION}_${ARCH}.deb"
dpkg-deb --root-owner-group --build "$DBGDIR" "$DBGFILE"

echo "Built ${DBGFILE}"
