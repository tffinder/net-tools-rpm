#!/usr/bin/env bash
# 在构建容器内运行：只从公开 yum/dnf 源下载现成 RPM，不会源码编译。
# 环境变量:
#   FAMILY(el7|el8|oe20)  ARCH(x86_64|aarch64)  OUT(默认 /w/dist)
#   MODE(download，默认 download；工作流只下载现成包)
#   DEPS(none|direct|full，默认 direct)   full 会连已安装依赖一起下载
set -o pipefail

FAMILY="${FAMILY:-el8}"
ARCH="${ARCH:-x86_64}"
OUT="${OUT:-/w/dist}"
MODE="${MODE:-download}"
DEPS="${DEPS:-direct}"
if [ "$MODE" != "download" ]; then
  echo "本仓库当前只支持 MODE=download；不会执行源码编译。" >&2
  exit 2
fi
case "$DEPS" in
  none|direct|full) ;;
  *) echo "DEPS 必须是 none、direct 或 full（收到：$DEPS）" >&2; exit 2 ;;
esac
DL=/w/dl

mkdir -p "$OUT" "$DL"
STATUS="$OUT/SUMMARY.txt"
MANIFEST="$OUT/MANIFEST.txt"
LOG="$OUT/build.log"
: > "$STATUS"; : > "$MANIFEST"; : > "$LOG"

log()  { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*" | tee -a "$LOG"; }
note() { echo "$*" >> "$STATUS"; }
mani() { echo "$*" >> "$MANIFEST"; }

# ============================================================ 一、源里下载
# 工具包名（各发行版基本一致）
TOOL_PKGS="net-snmp-utils fping mtr traceroute tcpdump iperf3 hping3 nmap nmap-ncat"
# 直接依赖（DEPS=direct 时额外抓，便于离线/最小化系统）
DIRECT_DEPS="net-snmp-libs libpcap ncurses-libs"

PKG=""
if command -v dnf >/dev/null 2>&1; then PKG=dnf; else PKG=yum; fi

setup_dl_tools() {
  if [ "$PKG" = "yum" ]; then
    rpm -q yum-utils >/dev/null 2>&1 || yum -y install yum-utils >/dev/null 2>&1 || true
  else
    rpm -q dnf-plugins-core >/dev/null 2>&1 || dnf -y install dnf-plugins-core >/dev/null 2>&1 || true
    rpm -q dnf-command\(download\) >/dev/null 2>&1 || dnf -y install 'dnf-command(download)' >/dev/null 2>&1 || true
  fi
  if command -v yumdownloader >/dev/null 2>&1; then DLTOOL=yumdownloader
  elif dnf download --help >/dev/null 2>&1; then DLTOOL="dnf download"
  else DLTOOL=""; fi
  log "下载工具: ${DLTOOL:-无}"
}

# 判断目标 RPM 是否已下载；依赖包数量变化不等于目标包成功。
has_package_in_dir() {
  local dir="$1" wanted="$2" f namearch
  for f in "$dir"/*.rpm; do
    [ -f "$f" ] || continue
    namearch="$(rpm -qp --qf '%{NAME} %{ARCH}' "$f" 2>/dev/null)" || continue
    if [ "$namearch" = "$wanted $ARCH" ] || [ "$namearch" = "$wanted noarch" ]; then
      return 0
    fi
  done
  return 1
}
has_package() { has_package_in_dir "$DL" "$1"; }

# 单个包名尝试下载到 $DL；成功必须找到同名 RPM。
dl_one() {
  local p="$1"
  shift
  local -a extra=("$@")
  local -a yum_extra=() arg
  [ -n "${DLTOOL:-}" ] || return 1
  local attempt="$DL/.attempt"
  rm -rf "$attempt"
  mkdir -p "$attempt"
  if [ "$DLTOOL" = "yumdownloader" ]; then
    # yumdownloader supports --resolve but not DNF's --alldeps switch.
    for arg in "${extra[@]}"; do
      [ "$arg" = "--alldeps" ] || yum_extra+=("$arg")
    done
    if yumdownloader --archlist="${ARCH},noarch" --destdir="$attempt" "${yum_extra[@]}" "$p" >>"$LOG" 2>&1; then
      :
    else
      rm -rf "$attempt"
      return 1
    fi
  else
    if dnf download --arch="${ARCH},noarch" --destdir="$attempt" "${extra[@]}" "$p" >>"$LOG" 2>&1; then
      :
    else
      rm -rf "$attempt"
      return 1
    fi
  fi
  if ! has_package_in_dir "$attempt" "$p"; then
    rm -rf "$attempt"
    return 1
  fi
  if ! cp -f "$attempt"/*.rpm "$DL/" >>"$LOG" 2>&1; then
    rm -rf "$attempt"
    return 1
  fi
  rm -rf "$attempt"
  return 0
}

# 仅剔除目标系统必备的基础包；运行时库、Perl、ncurses、OpenSSL 等都保留。
EXCLUDE_CORE='^(glibc(-common)?|bash|systemd|kernel(-.*)?|rpm(-.*)?|coreutils|filesystem|basesystem|setup|shadow-utils|chkconfig|util-linux|procps-ng|iproute|iputils|tzdata|initscripts|dracut|grub2(-.*)?|kmod|selinux-policy(-.*)?|libselinux|libsemanage|libsepol)$'

collect_from_repo() {
  local list="$TOOL_PKGS"
  [ "$DEPS" = "direct" ] && list="$TOOL_PKGS $DIRECT_DEPS"
  log "== 阶段一：从源下载（DEPS=$DEPS）=="

  local p
  local -a fallback=(--disablerepo='*' --enablerepo=nt-alma-baseos,nt-alma-appstream,nt-alma-powertools,nt-alma-extras,nt-epel8)
  for p in $list; do
    local -a extra=()
    case "$DEPS" in
      # 从目标公开源下载完整依赖闭包，不因构建容器已安装依赖而漏包。
      full|direct) case " $TOOL_PKGS " in *" $p "*) extra=(--resolve --alldeps);; esac ;;
      none) ;;
    esac
    if dl_one "$p" "${extra[@]}"; then
      log "  源内命中: $p"
      note "download $p OK"
      mani "download $p  来自已启用的目标公开源/EPEL 仓库集合"
    elif { [ "$FAMILY" = "el8" ] || [ "$FAMILY" = "oe20" ]; } && dl_one "$p" "${extra[@]}" "${fallback[@]}"; then
      log "  兼容源兜底命中: $p"
      note "download $p OK fallback"
      mani "download $p  来自公开 EL8 兼容兜底源（原生源缺包）"
    else
      log "  源内缺失: $p"
      note "download $p MISSING"
      mani "missing  $p  源内无此包"
    fi
  done

  # 部分发行版把 ncat 放在 nmap 主 RPM 内，而不是单独的 nmap-ncat 子包。
  if grep -q '^download nmap-ncat MISSING$' "$STATUS"; then
    local f has_ncat=0
    for f in "$DL"/nmap-*.rpm; do
      [ -f "$f" ] || continue
      rpm -qpl "$f" 2>/dev/null | grep -qE '/ncat$' && { has_ncat=1; break; }
    done
    if [ "$has_ncat" = 1 ]; then
      sed -i 's/^download nmap-ncat MISSING$/download nmap-ncat PROVIDED_BY_NMAP/' "$STATUS"
      sed -i 's/^missing  nmap-ncat  源内无此包$/provided nmap-ncat  由 nmap RPM 提供 ncat 命令/' "$MANIFEST"
      log "  ncat 已由 nmap 主 RPM 提供"
    fi
  fi

  # --resolve 可能带回多架构依赖（例如 i686）；归档只允许目标架构和 noarch。
  local f rpm_arch
  for f in "$DL"/*.rpm; do
    [ -f "$f" ] || continue
    rpm_arch="$(rpm -qp --qf '%{ARCH}' "$f" 2>/dev/null)" || continue
    if [ "$rpm_arch" != "$ARCH" ] && [ "$rpm_arch" != "noarch" ]; then
      log "  剔除非目标架构依赖: $(basename "$f") ($rpm_arch)"
      mani "exclude $(basename "$f")  非目标架构 $rpm_arch"
      rm -f "$f"
    fi
  done

  if [ "$DEPS" != "none" ]; then
    local f base rpm_name cnt=0
    for f in "$DL"/*.rpm; do
      [ -f "$f" ] || continue
      base="$(basename "$f")"
      rpm_name="$(rpm -qp --qf '%{NAME}' "$f" 2>/dev/null)" || rpm_name=""
      if echo "$rpm_name" | grep -qE "$EXCLUDE_CORE"; then
        log "  剔除核心包: $base"
        rm -f "$f"
      else
        cnt=$((cnt+1))
      fi
    done
    log "  依赖闭包保留 $cnt 个非核心包（已剔除目标机自带的基础包）"
  fi

  # 落盘到 OUT
  local n=0 copy_fail=0
  for f in "$DL"/*.rpm; do
    [ -f "$f" ] || continue
    if cp -f "$f" "$OUT/"; then
      n=$((n+1))
    else
      log "FAIL 复制 RPM 到 OUT: $(basename "$f")"
      note "copy $(basename "$f") FAILED"
      copy_fail=1
    fi
    mani "rpm      $(basename "$f")  $(rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH} | 依赖: %{REQUIRENAME}' "$f" 2>/dev/null | head -c 400)"
  done
  log "  从源下载得到 $n 个 RPM"
  return "$copy_fail"
}

# ============================================================ 二、下载产物整理与安装冒烟测试
# ============================================================ 主流程
log "==================== 开始 ===================="
log "family=$FAMILY arch=$ARCH MODE=$MODE DEPS=$DEPS 发行版=$( . /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}" )"

if bash /w/scripts/repo-setup.sh "$FAMILY" "$ARCH" >>"$LOG" 2>&1; then
  log "软件源与工具链就绪"
else
  log "WARN 软件源/工具链安装有问题，继续"
  note "repo-setup WARN"
fi

# deps=full 时把 openEuler 的 everything 源打开（默认关闭是为了省元数据时间）
if [ "$DEPS" = "full" ] && [ -f /etc/yum.repos.d/nettools-oe.repo ]; then
  sed -i '/^\[oe-everything\]/,/^enabled=/ s/^enabled=0/enabled=1/' /etc/yum.repos.d/nettools-oe.repo
  log "deps=full：已临时启用 openEuler everything 源"
fi

setup_dl_tools
if ! collect_from_repo; then
  log "FAIL 产物整理或 RPM 复制失败"
  note "collect FAILED"
fi

log "产物列表:"
ls -lh "$OUT"/*.rpm 2>/dev/null | tee -a "$LOG" || log "（没有任何 RPM 产出）"

log "提取运行时依赖（rpm -qpR）..."
{
  for f in "$OUT"/*.rpm; do
    [ -f "$f" ] || continue
    echo "### $(basename "$f")"
    rpm -qpR "$f" 2>/dev/null \
      | grep -v -E '^(rpmlib\(|/bin/sh$|/usr/bin/env$)' \
      | sort -u | sed 's/^/    /'
  done
} > "$OUT/DEPENDENCIES.txt" 2>/dev/null || true
cat "$OUT/DEPENDENCIES.txt" 2>/dev/null | tee -a "$LOG" >/dev/null || true

log "冒烟测试：把产出的 RPM 安装到当前容器并执行各命令"
{
  echo ""
  echo "=== 冒烟测试（$FAMILY/$ARCH，安装后再执行） ==="
  if [ "$DEPS" = "none" ]; then
    echo "SKIP deps=none：仅确认工具 RPM 下载；跳过依赖安装和命令运行检查。"
  elif ls "$OUT"/*.rpm >/dev/null 2>&1; then
    tool_names=(net-snmp-utils fping mtr traceroute tcpdump iperf3 hping3 nmap nmap-ncat)
    tool_rpms=()
    : > "$OUT/rpm-install.log"
    for f in "$OUT"/*.rpm; do
      [ -f "$f" ] || continue
      name="$(rpm -qp --qf '%{NAME}' "$f" 2>/dev/null)" || continue
      case " ${tool_names[*]} " in *" $name "*) continue;; esac
      if rpm -q "$name" >/dev/null 2>&1; then continue; fi
      if rpm -ivh --nodeps --replacepkgs --replacefiles "$f" >>"$OUT/rpm-install.log" 2>&1; then
        echo "Installed one missing dependency payload: $name" >>"$OUT/rpm-install.log"
      else
        echo "WARN: could not register dependency payload: $name" >>"$OUT/rpm-install.log"
      fi
    done
    for wanted in "${tool_names[@]}"; do
      for f in "$OUT"/*.rpm; do
        [ -f "$f" ] || continue
        name="$(rpm -qp --qf '%{NAME}' "$f" 2>/dev/null)" || continue
        if [ "$name" = "$wanted" ]; then
          tool_rpms+=("$f")
          break
        fi
      done
    done
    if [ "${#tool_rpms[@]}" -eq 0; then
      echo "  MISS 未找到可作命令冒烟测试的工具RPM"
    elif ! rpm -ivh --nodeps --replacepkgs --replacefiles "${tool_rpms[@]}" >>"$OUT/rpm-install.log" 2>&1; then
      echo "  MISS RPM 文件注册预检失败"
      tail -n 30 "$OUT/rpm-install.log"
    else
      echo "Required tool RPM payload registration passed (--nodeps); dependency resolution is validated on the target system, not this compatibility container."
    fi
    for cmd in "fping -v" "mtr --version" "traceroute --version" "tcpdump --version" \
               "iperf3 --version" "nmap --version" "ncat --version" "nping --version" \
               "snmpwalk -V" "snmpget -V" "hping3 --version"; do
      bin="${cmd%% *}"
      if command -v "$bin" >/dev/null 2>&1; then
        out="$(timeout 15 $cmd 2>&1)"
        rc=$?
        out="$(printf '%s\n' "$out" | head -2 | tr '\n' ' ')"
        if [ "$rc" -ne 0 ] || echo "$out" | grep -qiE 'error while loading shared libraries|command not found'; then
          printf '  MISS %-28s %s\n' "$cmd" "$out"
        else
          printf '  ok   %-28s %s\n' "$cmd" "$out"
        fi
      else
        printf '  MISS %-28s 未安装\n' "$cmd"
      fi
    done
    echo "--- 安装到容器里的文件清单 ---"
    rpm -ql fping mtr net-snmp-clients net-snmp-utils traceroute tcpdump iperf3 hping3 nmap nmap-ncat nmap-nping 2>/dev/null | sort
  else
    echo "(没有 RPM 可测)"
  fi
} > "$OUT/SMOKE-TEST.txt" 2>&1
cat "$OUT/SMOKE-TEST.txt" | tee -a "$LOG" >/dev/null || true

log "==================== 结束 ===================="
{
  echo "=========== $FAMILY / $ARCH 构建结果 ==========="
  cat "$STATUS"
  echo "--- 产物 ---"
  ls -l "$OUT"/*.rpm 2>/dev/null || echo "(无)"
  echo "--- 冒烟测试摘要 ---"
  grep -E '^  (ok|MISS)' "$OUT/SMOKE-TEST.txt" 2>/dev/null || echo "(无)"
} | tee "$OUT/BUILD-INFO.txt"

missing=0
for p in net-snmp-utils fping mtr traceroute tcpdump iperf3 hping3 nmap; do
  if ! grep -q "^download $p OK" "$STATUS" || ! has_package_in_dir "$OUT" "$p"; then
    log "FAIL 必需工具包未下载: $p"
    missing=1
  fi
done
if ! has_package_in_dir "$OUT" nmap-ncat && { ! grep -q '^download nmap-ncat PROVIDED_BY_NMAP$' "$STATUS" || ! grep -q '^download nmap OK' "$STATUS"; }; then
  log "FAIL ncat 未下载且未确认由 nmap 提供"
  missing=1
fi

if [ "$missing" -ne 0 ] || grep -q FAILED "$STATUS" || grep -q MISSING "$STATUS" || grep -q '^  MISS ' "$OUT/SMOKE-TEST.txt"; then
  echo "RPM validation failed: required RPM absent, dependency install failed, or a command smoke test failed." >&2
  grep -E '^(download .* (MISSING|FAILED)|copy .* FAILED|collect FAILED|  MISS )' "$STATUS" "$OUT/SMOKE-TEST.txt" >&2 || true
  exit 1
fi
exit 0
