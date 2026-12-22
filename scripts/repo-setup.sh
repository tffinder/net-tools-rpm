#!/usr/bin/env bash
# 在构建容器内配置公开软件源，供 yumdownloader/dnf download 下载现成 RPM。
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
  local id="$1" base="$2" enabled="${3:-1}"
  if curl -sfI --max-time 25 "$base/repodata/repomd.xml" >/dev/null 2>&1; then
    log "  额外源可用: $id -> $base"
    cat >> "$EXTRA_FILE" <<EOF
[$id]
name=$id
baseurl=$base
gpgcheck=0
enabled=$enabled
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
    # 先用容器自带源准备 dnf 插件，然后只保留麒麟官方源与 EPEL8 补充源。
    $PKG -y install 'dnf-command(config-manager)' >/dev/null 2>&1 || true
    rm -f /etc/yum.repos.d/*.repo
    probe_repo nt-kylin-v10sp3-base "https://updates.kylinos.cn/NS/V10/V10SP3/os/adv/lic/base/${ARCH}"
    probe_repo nt-kylin-v10sp3-updates "https://updates.kylinos.cn/NS/V10/V10SP3/os/adv/lic/updates/${ARCH}"
    # Fedora archive 目前有反爬挑战；改用 USTC 的公开 EPEL8 镜像。
    # EPEL8 is only enabled in the explicit compatible-fallback attempt. This
    # prevents native Kylin packages resolving against EL8/EPEL duplicates.
    probe_repo nt-epel8 "https://mirrors.ustc.edu.cn/epel/8/Everything/${ARCH}" 0
    # 仅在麒麟官方源和 EPEL8 都缺包时，才由脚本显式启用 EL8 兼容兜底源。
    probe_repo nt-alma-baseos "https://repo.almalinux.org/almalinux/8/BaseOS/${ARCH}/os" 0
    probe_repo nt-alma-appstream "https://repo.almalinux.org/almalinux/8/AppStream/${ARCH}/os" 0
    probe_repo nt-alma-powertools "https://repo.almalinux.org/almalinux/8/PowerTools/${ARCH}/os" 0
    probe_repo nt-alma-extras "https://repo.almalinux.org/almalinux/8/extras/${ARCH}/os" 0
    ;;
  oe20)
    # 使用 CTYunOS 2.0.1 原生公开 yum 源，不以 openEuler/AlmaLinux 包冒充 CTYunOS 包。
    rm -f /etc/yum.repos.d/*.repo
    probe_repo nt-ctyun-everything "https://repo.ctyun.cn/hostos/ctyunos-2.0.1/everything/${ARCH}"
    probe_repo nt-ctyun-update "https://repo.ctyun.cn/hostos/ctyunos-2.0.1/update/${ARCH}"
    # 仅作为缺包兜底；CTYunOS 原生源优先。
    probe_repo nt-epel8 "https://mirrors.ustc.edu.cn/epel/8/Everything/${ARCH}" 0
    probe_repo nt-alma-baseos "https://repo.almalinux.org/almalinux/8/BaseOS/${ARCH}/os" 0
    probe_repo nt-alma-appstream "https://repo.almalinux.org/almalinux/8/AppStream/${ARCH}/os" 0
    probe_repo nt-alma-powertools "https://repo.almalinux.org/almalinux/8/PowerTools/${ARCH}/os" 0
    probe_repo nt-alma-extras "https://repo.almalinux.org/almalinux/8/extras/${ARCH}/os" 0
    log "已配置 CTYunOS 2.0.1 原生公开源；只有原生源缺包时才启用兼容兜底源"
    ;;
  *)
    log "未知 family: $FAMILY"; exit 1 ;;
esac

# 只装“下载 RPM 需要”的插件；工作流不安装编译工具链
if [ "$PKG" = "yum" ]; then
  rpm -q yum-utils >/dev/null 2>&1 || $PKG -y install yum-utils >/dev/null 2>&1 || log "WARN 无法安装 yum-utils"
else
  rpm -q dnf-plugins-core >/dev/null 2>&1 || $PKG -y install dnf-plugins-core >/dev/null 2>&1 || log "WARN 无法安装 dnf-plugins-core"
fi
log "下载工具: $(command -v yumdownloader || echo 'dnf download')"
log "os: $( . /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}" ) / $(uname -m)"
