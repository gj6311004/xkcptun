#!/bin/bash
# 鏋勫缓 xkcptun 鐨勪笁涓?deb 瀹夎鍖咃細server / client / spy
#
# 榛樿浣跨敤闈欐€侀摼鎺ワ紙-static锛夛紝鐢熸垚鐨勪簩杩涘埗涓嶄緷璧?libevent-2.1-7锛?# 鍙湪浠绘剰 amd64 Ubuntu / Debian 涓婄洿鎺ュ畨瑁呰繍琛屻€?# 濡傞渶鍔ㄦ€侀摼鎺ョ増鏈細STATIC=0 ./package_deb.sh
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

VERSION=$(grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' version.h 2>/dev/null | head -n 1 || echo "1.0.9")
ARCH=$(dpkg --print-architecture 2>/dev/null || echo "amd64")
STATIC=${STATIC:-1}
MAINTAINER=${MAINTAINER:-"liudf0716 <liudf0716@gmail.com>"}

BUILD_DIR="build-deb"
DIST_DIR="$SCRIPT_DIR/dist"
mkdir -p "$DIST_DIR"
# 娓呮帀鍘嗗彶浜х墿锛岄伩鍏嶆棫 deb锛堝惈鍏跺畠鏋舵瀯锛夋贩杩涙湰娆¤緭鍑?rm -f "$DIST_DIR"/*.deb

if [ "$STATIC" = "1" ]; then
	echo "=== 鏋勫缓 xkcptun ${VERSION} (闈欐€侀摼鎺? ==="
	LINK_FLAGS="-static"
	PKG_DEPENDS="libc6"
	TAG="static"
else
	echo "=== 鏋勫缓 xkcptun ${VERSION} (鍔ㄦ€侀摼鎺? ==="
	LINK_FLAGS=""
	PKG_DEPENDS="libc6, libevent-2.1-7 | libevent-2.1-6, libevent-core-2.1-7 | libevent-core-2.1-6"
	TAG="dynamic"
fi

cmake -S . -B "$BUILD_DIR" -DCMAKE_BUILD_TYPE=Release \
	-DCMAKE_EXE_LINKER_FLAGS="$LINK_FLAGS" \
	-DAUTO_INSTALL_DEPS=OFF
cmake --build "$BUILD_DIR" -j"$(nproc)"

for bin in xkcp_server xkcp_client xkcp_spy; do
	if [ ! -x "$BUILD_DIR/$bin" ]; then
		echo "缂哄皯鏋勫缓浜х墿: $BUILD_DIR/$bin" >&2
		exit 1
	fi
	strip "$BUILD_DIR/$bin" 2>/dev/null || true
done

# package_one <pkgname> <main binary> <description>
# 渚濊禆鍏ㄥ眬鍙橀噺锛歏ERSION ARCH PKG_DEPENDS MAINTAINER BUILD_DIR DIST_DIR
package_one() {
	local pkg="$1"
	local bin="$2"
	local desc="$3"
	local root="/tmp/pkg_${pkg}"

	rm -rf "$root"
	mkdir -p "$root/DEBIAN" "$root/usr/bin" "$root/usr/share/doc/${pkg}"

	install -m 0755 "$BUILD_DIR/$bin" "$root/usr/bin/$bin"
	cp LICENSE "$root/usr/share/doc/${pkg}/copyright" 2>/dev/null || true

	cat > "$root/DEBIAN/control" << CTRL
Package: ${pkg}
Version: ${VERSION}
Section: net
Priority: optional
Architecture: ${ARCH}
Maintainer: ${MAINTAINER}
Installed-Size: $(du -sk "$root" | cut -f1)
Depends: ${PKG_DEPENDS}
Description: ${desc}
 xkcptun is a KCP based, loss-resilient encrypted tunnel implemented in C
 on top of libevent2. This package ships the ${bin} binary ($TAG build).
CTRL

	local deb="$DIST_DIR/${pkg}_${VERSION}_${ARCH}.deb"
	dpkg-deb --build --root-owner-group "$root" "$deb"
	echo "宸茬敓鎴? $deb"
	rm -rf "$root"
}

# -------------------------------------------------------------
# 1. 鏈嶅姟绔?# -------------------------------------------------------------
package_one "xkcptun-server" "xkcp_server" \
	"High speed and loss-resilient encrypted KCP tunnel server"

SRV_ROOT="/tmp/pkg_xkcptun-server"
rm -rf "$SRV_ROOT"
mkdir -p "$SRV_ROOT/DEBIAN" "$SRV_ROOT/usr/bin" \
	"$SRV_ROOT/etc/xkcptun" "$SRV_ROOT/lib/systemd/system" \
	"$SRV_ROOT/usr/share/doc/xkcptun-server"
install -m 0755 "$BUILD_DIR/xkcp_server" "$SRV_ROOT/usr/bin/xkcp_server"
cp LICENSE "$SRV_ROOT/usr/share/doc/xkcptun-server/copyright" 2>/dev/null || true

cat > "$SRV_ROOT/etc/xkcptun/server.toml" << 'TOML'
# xkcptun server 閰嶇疆
[global]
syslog = true
mon_port = 9087
local_port = 9089
key = "7f7ac683d720e1437019692eadb0b811"
mode = "fast3"
mtu = 1350
sndwnd = 1024
rcvwnd = 1024
TOML

cat > "$SRV_ROOT/lib/systemd/system/xkcp_server.service" << 'SVC'
[Unit]
Description=xkcptun Server Service
Documentation=https://github.com/liudf0716/xkcptun
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
ExecStart=/usr/bin/xkcp_server -c /etc/xkcptun/server.toml -f
Restart=always
RestartSec=5
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
SVC

cat > "$SRV_ROOT/DEBIAN/control" << CTRL
Package: xkcptun-server
Version: ${VERSION}
Section: net
Priority: optional
Architecture: ${ARCH}
Maintainer: ${MAINTAINER}
Installed-Size: $(du -sk "$SRV_ROOT" | cut -f1)
Depends: ${PKG_DEPENDS}
Description: High speed and loss-resilient encrypted KCP tunnel server
 xkcptun is a KCP based, loss-resilient encrypted tunnel implemented in C
 on top of libevent2. This package ships xkcp_server (${TAG} build).
CTRL

echo "/etc/xkcptun/server.toml" > "$SRV_ROOT/DEBIAN/conffiles"

cat > "$SRV_ROOT/DEBIAN/postinst" << 'POST'
#!/bin/sh
set -e
if [ -d /run/systemd/system ]; then
	systemctl daemon-reload >/dev/null 2>&1 || true
	systemctl enable xkcp_server.service >/dev/null 2>&1 || true
fi
exit 0
POST
chmod 0755 "$SRV_ROOT/DEBIAN/postinst"

cat > "$SRV_ROOT/DEBIAN/prerm" << 'PRERM'
#!/bin/sh
set -e
if [ "$1" = "remove" ] || [ "$1" = "purge" ]; then
	if [ -d /run/systemd/system ]; then
		systemctl stop xkcp_server.service >/dev/null 2>&1 || true
		systemctl disable xkcp_server.service >/dev/null 2>&1 || true
	fi
fi
exit 0
PRERM
chmod 0755 "$SRV_ROOT/DEBIAN/prerm"

cat > "$SRV_ROOT/DEBIAN/postrm" << 'POSTRM'
#!/bin/sh
set -e
if [ -d /run/systemd/system ]; then
	systemctl daemon-reload >/dev/null 2>&1 || true
fi
exit 0
POSTRM
chmod 0755 "$SRV_ROOT/DEBIAN/postrm"

SRV_DEB="$DIST_DIR/xkcptun-server_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$SRV_ROOT" "$SRV_DEB"
echo "宸茬敓鎴? $SRV_DEB"
rm -rf "$SRV_ROOT"

# -------------------------------------------------------------
# 2. 瀹㈡埛绔?# -------------------------------------------------------------
CLI_ROOT="/tmp/pkg_xkcptun-client"
rm -rf "$CLI_ROOT"
mkdir -p "$CLI_ROOT/DEBIAN" "$CLI_ROOT/usr/bin" \
	"$CLI_ROOT/etc/xkcptun" "$CLI_ROOT/lib/systemd/system" \
	"$CLI_ROOT/usr/share/doc/xkcptun-client"
install -m 0755 "$BUILD_DIR/xkcp_client" "$CLI_ROOT/usr/bin/xkcp_client"
cp LICENSE "$CLI_ROOT/usr/share/doc/xkcptun-client/copyright" 2>/dev/null || true

cat > "$CLI_ROOT/etc/xkcptun/client.toml" << 'TOML'
# xkcptun client 閰嶇疆
[global]
remote_addr = "127.0.0.1"        # 鏇挎崲涓鸿繙绔?VPS IP
remote_port = 9089
mode = "fast3"
fec = 1
key = "7f7ac683d720e1437019692eadb0b811"

# DNS 闅ч亾锛氭湰鍦?5353 缁?KCP 杞彂鍒?8.8.8.8:53
[[tunnels]]
name = "dns_tunnel"
proto = "udp"
local_port = 5353
target_addr = "8.8.8.8"
target_port = 53

# TCP 閫忔槑閲嶅畾鍚戦毀閬?[[tunnels]]
name = "redir_tunnel"
local_port = 12345
proxy_type = "redir"
TOML

cat > "$CLI_ROOT/lib/systemd/system/xkcp_client.service" << 'SVC'
[Unit]
Description=xkcptun Client Service
Documentation=https://github.com/liudf0716/xkcptun
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
ExecStart=/usr/bin/xkcp_client -c /etc/xkcptun/client.toml -f
Restart=always
RestartSec=5
LimitNOFILE=1048576

[Install]
WantedBy=multi-user.target
SVC

cat > "$CLI_ROOT/DEBIAN/control" << CTRL
Package: xkcptun-client
Version: ${VERSION}
Section: net
Priority: optional
Architecture: ${ARCH}
Maintainer: ${MAINTAINER}
Installed-Size: $(du -sk "$CLI_ROOT" | cut -f1)
Depends: ${PKG_DEPENDS}
Description: High speed and loss-resilient encrypted KCP tunnel client
 xkcptun is a KCP based, loss-resilient encrypted tunnel implemented in C
 on top of libevent2. This package ships xkcp_client (${TAG} build).
CTRL

echo "/etc/xkcptun/client.toml" > "$CLI_ROOT/DEBIAN/conffiles"

cat > "$CLI_ROOT/DEBIAN/postinst" << 'POST'
#!/bin/sh
set -e
if [ -d /run/systemd/system ]; then
	systemctl daemon-reload >/dev/null 2>&1 || true
	systemctl enable xkcp_client.service >/dev/null 2>&1 || true
fi
exit 0
POST
chmod 0755 "$CLI_ROOT/DEBIAN/postinst"

cat > "$CLI_ROOT/DEBIAN/prerm" << 'PRERM'
#!/bin/sh
set -e
if [ "$1" = "remove" ] || [ "$1" = "purge" ]; then
	if [ -d /run/systemd/system ]; then
		systemctl stop xkcp_client.service >/dev/null 2>&1 || true
		systemctl disable xkcp_client.service >/dev/null 2>&1 || true
	fi
fi
exit 0
PRERM
chmod 0755 "$CLI_ROOT/DEBIAN/prerm"

cat > "$CLI_ROOT/DEBIAN/postrm" << 'POSTRM'
#!/bin/sh
set -e
if [ -d /run/systemd/system ]; then
	systemctl daemon-reload >/dev/null 2>&1 || true
fi
exit 0
POSTRM
chmod 0755 "$CLI_ROOT/DEBIAN/postrm"

CLI_DEB="$DIST_DIR/xkcptun-client_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$CLI_ROOT" "$CLI_DEB"
echo "宸茬敓鎴? $CLI_DEB"
rm -rf "$CLI_ROOT"

# -------------------------------------------------------------
# 3. 鐩戞帶宸ュ叿 xkcp_spy
# -------------------------------------------------------------
SPY_ROOT="/tmp/pkg_xkcptun-spy"
rm -rf "$SPY_ROOT"
mkdir -p "$SPY_ROOT/DEBIAN" "$SPY_ROOT/usr/bin" \
	"$SPY_ROOT/usr/share/doc/xkcptun-spy"
install -m 0755 "$BUILD_DIR/xkcp_spy" "$SPY_ROOT/usr/bin/xkcp_spy"
cp LICENSE "$SPY_ROOT/usr/share/doc/xkcptun-spy/copyright" 2>/dev/null || true

cat > "$SPY_ROOT/DEBIAN/control" << CTRL
Package: xkcptun-spy
Version: ${VERSION}
Section: net
Priority: optional
Architecture: ${ARCH}
Maintainer: ${MAINTAINER}
Installed-Size: $(du -sk "$SPY_ROOT" | cut -f1)
Depends: ${PKG_DEPENDS}
Description: Monitoring and status CLI for xkcptun
 xkcp_spy queries the monitor port of a running xkcp_server or xkcp_client
 and prints session statistics. Ships xkcp_spy (${TAG} build).
CTRL

SPY_DEB="$DIST_DIR/xkcptun-spy_${VERSION}_${ARCH}.deb"
dpkg-deb --build --root-owner-group "$SPY_ROOT" "$SPY_DEB"
echo "宸茬敓鎴? $SPY_DEB"
rm -rf "$SPY_ROOT"

echo
echo "=== 鍏ㄩ儴 deb 瀹夎鍖呭凡鐢熸垚 (${TAG}) ==="
ls -lh "$DIST_DIR"/*.deb
