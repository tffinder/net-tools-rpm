#!/usr/bin/env bash
# 在构建容器内配置软件源并安装构建工具链。
# 用法: repo-setup.sh <family> <arch>       family: el7 | el8 | oe20
set -u

FAMILY="${1:-el8}"
ARCH="${2:-x86_64}"

log() { echo "[repo-setup] $*"; }

if command -v dnf >/dev/null 2>&1; then PKG=dnf; else PKG=yum; fi
log "family=$FAMILY arch=$ARCH pkgmgr=$PKG"

case "$FAMILY" in
  el7)
    rm -f /etc/yum.repos.d/*.repo
    if [ "$ARCH" = "aarch64" ]; then
      BASE="https://vault.centos.org/altarch/7.9.2009"
    else
      BASE="https://vault.centos.org/7.9.2009"
    fi
    cat > /etc/yum.repos.d/nettools-vault.repo <<EOF
[nt-base]
name=CentOS 7.9 base (vault)
baseurl=${BASE}/os/${ARCH}/
gpgcheck=0
enabled=1
skip_if_unavailable=1

[nt-updates]
name=CentOS 7.9 updates (vault)
baseurl=${BASE}/updates/${ARCH}/
gpgcheck=0
enabled=1
skip_if_unavailable=1

[nt-extras]
name=CentOS 7.9 extras (vault)
baseurl=${BASE}/extras/${ARCH}/
gpgcheck=0
enabled=1
skip_if_unavailable=1
EOF
    ;;
  el8)
    # AlmaLinux / Rocky 自带可用源；尽量打开 CRB/PowerTools 以便取到 -devel 包
    $PKG -y install 'dnf-command(config-manager)' >/dev/null 2>&1 || true
    dnf config-manager --set-enabled powertools >/dev/null 2>&1 || \
      dnf config-manager --set-enabled crb >/dev/null 2>&1 || true
    ;;
  oe20)
    # openEuler 官方镜像一般已带可用源；失败则显式写入
    if ! $PKG -y makecache >/dev/null 2>&1; then
      log "默认源不可用，写入 repo.openeuler.org 源"
      rm -f /etc/yum.repos.d/*.repo
      cat > /etc/yum.repos.d/nettools-oe.repo <<EOF
[oe-os]
name=openEuler 20.03-LTS-SP4 OS
baseurl=https://repo.openeuler.org/openEuler-20.03-LTS-SP4/OS/\$basearch/
gpgcheck=0
enabled=1
skip_if_unavailable=1

[oe-everything]
name=openEuler 20.03-LTS-SP4 everything
baseurl=https://repo.openeuler.org/openEuler-20.03-LTS-SP4/everything/\$basearch/
gpgcheck=0
enabled=1
skip_if_unavailable=1

[oe-update]
name=openEuler 20.03-LTS-SP4 update
baseurl=https://repo.openeuler.org/openEuler-20.03-LTS-SP4/update/\$basearch/
gpgcheck=0
enabled=1
skip_if_unavailable=1
EOF
    fi
    ;;
  *)
    log "未知 family: $FAMILY"; exit 1 ;;
esac

$PKG -y makecache >/dev/null 2>&1 || log "makecache 失败（继续）"

ESSENTIAL="rpm-build gcc gcc-c++ make perl"
EXTRA="ncurses-devel openssl-devel zlib-devel xz bzip2 tar patch which file autoconf automake libtool pkgconfig flex bison"

log "安装必需工具链: $ESSENTIAL"
$PKG -y install $ESSENTIAL >/dev/null 2>&1 || true

for p in $ESSENTIAL $EXTRA; do
  if ! rpm -q "$p" >/dev/null 2>&1; then
    $PKG -y install "$p" >/dev/null 2>&1 || log "WARN 无法安装 $p"
  fi
done

log "工具链检查:"
for c in rpmbuild gcc make perl; do
  if command -v "$c" >/dev/null 2>&1; then log "  ok   $c"; else log "  MISS $c"; fi
done
log "os: $( . /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}" ) / $(uname -m)"
