#!/usr/bin/env bash
# 在构建容器内配置软件源（同时作为“下载现成 RPM”的来源）并安装工具链。
# 用法: repo-setup.sh <family> <arch>       family: el7 | el8 | oe20
set -u

FAMILY="${1:-el8}"
ARCH="${2:-x86_64}"

log() { echo "[repo-setup] $*"; }

if command -v dnf >/dev/null 2>&1; then PKG=dnf; else PKG=yum; fi
log "family=$FAMILY arch=$ARCH pkgmgr=$PKG"

EXTRA_FILE=/etc/yum.repos.d/nettools-extra.repo
: > "$EXTRA_FILE"

# 探测某个额外源是否可用，可用就写入 repo 文件
probe_repo() {
  local id="$1" base="$2"
  if curl -sfI --max-time 25 "$base/repodata/repomd.xml" >/dev/null 2>&1; then
    log "  额外源可用: $id -> $base"
    cat >> "$EXTRA_FILE" <<EOF
[$id]
name=$id
baseurl=$base
gpgcheck=0
enabled=1
skip_if_unavailable=1
EOF
    return 0
  fi
  log "  额外源不可用: $id -> $base"
  return 1
}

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
    # EPEL7（fping / mtr / iperf3 / hping3 等在这里）
    probe_repo nt-epel7 "https://archives.fedoraproject.org/pub/archive/epel/7/${ARCH}"
    probe_repo nt-epel7b "https://dl.fedoraproject.org/pub/archive/epel/7/${ARCH}"
    ;;
  el8)
    # AlmaLinux / Rocky 自带可用源；打开 CRB/PowerTools 以取到 -devel
    $PKG -y install 'dnf-command(config-manager)' >/dev/null 2>&1 || true
    dnf config-manager --set-enabled powertools >/dev/null 2>&1 || \
      dnf config-manager --set-enabled crb >/dev/null 2>&1 || true
    # EPEL8（fping / mtr / iperf3 / hping3 等在这里）
    probe_repo nt-epel8 "https://archives.fedoraproject.org/pub/archive/epel/8/Everything/${ARCH}"
    # 麒麟官方公开源：探测并打印结果（默认不启用，避免与 el8 源混用）
    for kv in V10SP3 V10SP2 V10SP1; do
      for kp in "os/adv/lic/base" "os/adv/lic/updates" "update/adv/lic/base"; do
        curl -sfI --max-time 15 "https://update.cs2c.com.cn/NS/V10/${kv}/${kp}/${ARCH}/repodata/repomd.xml" >/dev/null 2>&1 \
          && log "  麒麟源探测可用: https://update.cs2c.com.cn/NS/V10/${kv}/${kp}/${ARCH}/（未启用，仅记录）" \
          && break 2
      done
    done
    ;;
  oe20)
    # 无论容器是 openEuler 还是 el8（aarch64 兜底），都把源指向 openEuler 20.03-LTS-SP4 官方仓库，
    # 这样下载到的就是 CTYunOS 2.0.1 同代（openEuler 20.03 LTS）的包。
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

[oe-epol]
name=openEuler 20.03-LTS-SP4 EPOL
baseurl=https://repo.openeuler.org/openEuler-20.03-LTS-SP4/EPOL/main/\$basearch/
gpgcheck=0
enabled=1
skip_if_unavailable=1
EOF
    log "已写入 openEuler 20.03-LTS-SP4 官方源（OS/everything/update/EPOL）"
    # CTYunOS 官方镜像站：探测并记录（可用则启用，得到更贴近 CTYunOS 的包）
    for cp in "CTYunOS/2.0.1/os" "ctyunos/2.0.1/os" "CTYunOS-2.0.1/os" "ctyunos2.0.1/os"; do
      if probe_repo nt-ctyun "https://mirrors.ctyun.cn/${cp}/${ARCH}"; then break; fi
    done
    ;;
  *)
    log "未知 family: $FAMILY"; exit 1 ;;
esac

$PKG -y makecache >/dev/null 2>&1 || log "makecache 失败（继续）"

ESSENTIAL="rpm-build gcc gcc-c++ make perl flex bison"
EXTRA="ncurses-devel openssl-devel zlib-devel xz bzip2 tar patch which file autoconf automake libtool pkgconfig"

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
