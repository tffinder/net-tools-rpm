#!/usr/bin/env bash
# 在构建容器内运行：只从公开 yum/dnf 源下载现成 RPM，不会源码编译。
# 环境变量:
#   FAMILY(el7|el8|oe20)  ARCH(x86_64|aarch64)  OUT(默认 /w/dist)
#   MODE(download，默认 download；工作流只下载现成包)
#   DEPS(none|direct|full，默认 direct)   full 会连已安装依赖一起下载
set -u

FAMILY="${FAMILY:-el8}"
ARCH="${ARCH:-x86_64}"
OUT="${OUT:-/w/dist}"
MODE="${MODE:-download}"
DEPS="${DEPS:-direct}"
if [ "$MODE" != "download" ]; then
  echo "本仓库当前只支持 MODE=download；不会执行源码编译。" >&2
  exit 2
fi
SOURCES=/w/SOURCES
TOP=/w/rpmbuild
STAGE=/w/build
DL=/w/dl

mkdir -p "$OUT" "$SOURCES" "$TOP"/{BUILD,BUILDROOT,RPMS,SRPMS} "$STAGE" "$DL"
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
has_package() {
  local wanted="$1" f name
  for f in "$DL"/*.rpm; do
    [ -f "$f" ] || continue
    name="$(rpm -qp --qf '%{NAME}' "$f" 2>/dev/null)" || continue
    [ "$name" = "$wanted" ] && return 0
  done
  return 1
}

# 单个包名尝试下载到 $DL；成功必须找到同名 RPM。
dl_one() {
  local p="$1" extra="${2:-}"
  [ -n "${DLTOOL:-}" ] || return 1
  # shellcheck disable=SC2086
  if [ "$DLTOOL" = "yumdownloader" ]; then
    yumdownloader --archlist="${ARCH},noarch" --destdir="$DL" $extra "$p" >>"$LOG" 2>&1
  else
    dnf download --arch="${ARCH},noarch" --destdir="$DL" $extra "$p" >>"$LOG" 2>&1
  fi
  has_package "$p"
}

# DEPS=full 时下载完整依赖闭包，并剔除核心基础包（目标机本来就装着的）
EXCLUDE_CORE='^(glibc|bash|systemd|kernel|rpm-|rpm-libs|rpm-build|rpm-sign|coreutils|grub|dracut|selinux|libselinux|libsemanage|libsepol|pam|shadow|setup|bzip2|xz|gzip|sed|grep|findutils|diffutils|util-linux|libmount|libblkid|libuuid|libcap-|libcap$|kmod|hwdata|ncurses-base|info|less|man-db|groff-base|which|hostname|iproute|iputils|procps|psmisc|gawk|m4|patch|file|make|perl|python|readline|ncurses$|tzdata|audit|popt|chkconfig|dbus|expat|libffi|sqlite|gdbm|mpfr|gmp|nettle|libidn|libcom_err|keyutils|krb5|libssh(-|$)|openldap|libcurl|curl|wget|lua|pcre|openssl|zlib|libgcc|libstdc|libxml2|libyaml|json-c|elfutils|libacl|libattr|libnl|jansson|nss|nspr|lzo|brotli|libpsl|libnghttp|libmetalink|libdb|db4|gdbm|slang|newt)'

collect_from_repo() {
  local list="$TOOL_PKGS"
  [ "$DEPS" = "direct" ] && list="$TOOL_PKGS $DIRECT_DEPS"
  log "== 阶段一：从源下载（DEPS=$DEPS）=="

  local p fallback="--enablerepo=nt-alma-baseos,nt-alma-appstream,nt-alma-powertools,nt-alma-extras,nt-epel8"
  for p in $list; do
    local extra=""
    case "$DEPS" in
      # 工具包做依赖闭包解析，保证把 libtcl / libpcap / net-snmp-libs 这类依赖一起带上
      full) case " $TOOL_PKGS " in *" $p "*) extra="--resolve --alldeps";; *) extra="";; esac ;;
      direct) case " $TOOL_PKGS " in *" $p "*) extra="--resolve";; *) extra="";; esac ;;
      *) extra="" ;;
    esac
    if dl_one "$p" "$extra"; then
      log "  源内命中: $p"
      note "download $p OK"
      mani "download $p  来自已启用的目标公开源/EPEL 仓库集合"
    elif { [ "$FAMILY" = "el8" ] || [ "$FAMILY" = "oe20" ]; } && dl_one "$p" "$extra $fallback"; then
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

  if [ "$DEPS" != "none" ]; then
    local f base cnt=0
    for f in "$DL"/*.rpm; do
      [ -f "$f" ] || continue
      base="$(basename "$f")"
      if echo "$base" | grep -qE "$EXCLUDE_CORE"; then
        log "  剔除核心包: $base"
        rm -f "$f"
      else
        cnt=$((cnt+1))
      fi
    done
    log "  依赖闭包保留 $cnt 个非核心包（已剔除目标机自带的基础包）"
  fi

  # 落盘到 OUT
  local n=0
  for f in "$DL"/*.rpm; do
    [ -f "$f" ] || continue
    cp -f "$f" "$OUT/" && n=$((n+1))
    mani "rpm      $(basename "$f")  $(rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH} | 依赖: %{REQUIRENAME}' "$f" 2>/dev/null | head -c 400)"
  done
  log "  从源下载得到 $n 个 RPM"
}

# ============================================================ 二、下载产物整理与安装冒烟测试
srcdir_of() { tar -tf "$SOURCES/$1" 2>/dev/null | head -1 | cut -d/ -f1; }

rpm_build() {
  local name="$1" spec="$2" ver="$3" file="$4" extra="${5:-}" srcdir plog
  srcdir="$(srcdir_of "$file")"
  if [ -z "$srcdir" ]; then
    log "FAIL $name: 无法识别源码目录（$file 解包失败）"
    note "build $name FAILED unpack"; mani "built $name FAILED unpack"
    return 1
  fi
  log "==> 源码编译 $name $ver   (srcdir=$srcdir)"
  log "    源码: $SRC_URL"
  mkdir -p "$OUT/logs"
  plog="$OUT/logs/$name.log"
  local defs=(--define "srcver $ver" --define "srcfile $file" --define "srcdir $srcdir")
  [ -n "$extra" ] && defs+=(--define "srcdate $extra")
  if rpmbuild -bb "/w/specs/$spec" "${defs[@]}" \
      --define "_topdir $TOP" --define "_sourcedir $SOURCES" \
      --define "_builddir $TOP/BUILD" --define "_rpmdir $TOP/RPMS" \
      --define "_specdir /w/specs" --define "_srcrpmdir $TOP/SRPMS" \
      --define "_unpackaged_files_terminate_build 0" \
      --define "debug_package %{nil}" \
      --nodeps >"$plog" 2>&1; then
    log "    OK  $name $ver"
    note "build $name $ver OK  ($file)"
    mani "built   $name $ver  由源码 rpmbuild 生成（源内无此包）"
    cat "$plog" >> "$LOG"
    return 0
  fi
  log "    FAIL $name $ver"
  {
    echo "----- $name 失败：日志行数 $(wc -l < "$plog" | tr -d ' ') -----"
    echo "----- $name 失败：关键错误行 -----"
    grep -n -i -E 'error|错误|cannot|No such|not found|not available|No package|undefined reference|unrecognized|Failed|failed' "$plog" | head -30
    echo "----- $name 失败：日志开头 80 行 -----"
    head -n 80 "$plog"
    echo "----- $name 失败：输出尾部 150 行 -----"
    tail -n 150 "$plog"
  } | sed 's/^/    | /' | tee -a "$LOG"
  note "build $name $ver FAILED build"; mani "built   $name $ver FAILED"
  return 1
}

resolve_src() {
  SRC_FILE="$1"; shift
  local u
  rm -f "$SOURCES/$SRC_FILE"
  for u in "$@"; do
    if curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 900 \
         -o "$SOURCES/$SRC_FILE.part" "$u" 2>>"$LOG"; then
      mv "$SOURCES/$SRC_FILE.part" "$SOURCES/$SRC_FILE"; SRC_URL="$u"; return 0
    fi
    rm -f "$SOURCES/$SRC_FILE.part"
  done
  SRC_URL=""; return 1
}

build_libpcap() {
  local v ok=0 d plog="$OUT/logs/libpcap.log"
  mkdir -p "$OUT/logs"
  for v in 1.10.5 1.10.4 1.10.3; do
    if resolve_src "libpcap-$v.tar.gz" \
        "https://www.tcpdump.org/release/libpcap-$v.tar.gz" \
        "https://github.com/the-tcpdump-group/libpcap/archive/refs/tags/libpcap-$v.tar.gz"; then
      ok=1; break
    fi
  done
  [ "$ok" = 1 ] || { log "FAIL libpcap: 下载失败"; note "libpcap - FAILED download"; return 1; }
  rm -rf "$STAGE/libpcap"; mkdir -p "$STAGE/libpcap"
  tar -xf "$SOURCES/$SRC_FILE" -C "$STAGE/libpcap" >"$plog" 2>&1
  d="$(ls -d "$STAGE"/libpcap/*/ | head -1)"
  {
    echo "### configure"
    ( cd "$d" && ( ./configure --prefix=/opt/nettools/libpcap --disable-shared --enable-static --without-libnl \
        || ./configure --prefix=/opt/nettools/libpcap --disable-shared --enable-static ) ) 2>&1
    echo "### make"
    ( cd "$d" && make -j"$(nproc)" ) 2>&1
    echo "### make install"
    ( cd "$d" && make install ) 2>&1
  } >"$plog" 2>&1
  if [ -f /opt/nettools/libpcap/lib/libpcap.a ]; then
    log "    内置 libpcap $v 已安装到 /opt/nettools/libpcap"
    note "libpcap $v (build-only, static) OK"
    cat "$plog" >> "$LOG"
  else
    log "FAIL 内置 libpcap 构建失败"
    {
      echo "----- libpcap 失败：关键错误行 -----"
      grep -n -i -E 'error|错误|cannot|No such|not found|not available|undefined reference|unrecognized|Failed|failed' "$plog" | head -30
      echo "----- libpcap 失败：输出尾部 150 行 -----"
      tail -n 150 "$plog"
    } | sed 's/^/    | /' | tee -a "$LOG"
    note "libpcap $v FAILED build"; return 1
  fi
}

pkg_fping() {
  local v ok=0
  for v in 5.6 5.5 5.4; do
    resolve_src "fping-$v.tar.gz" \
      "https://github.com/schweikert/fping/releases/download/v$v/fping-$v.tar.gz" \
      "https://github.com/schweikert/fping/archive/refs/tags/v$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build fping FAILED download"; return 1; }
  rpm_build fping fping.spec "$v" "$SRC_FILE"
}
pkg_mtr() {
  local v ok=0
  for v in 0.96 0.95 0.94; do
    resolve_src "mtr-$v.tar.gz" \
      "https://github.com/traviscross/mtr/releases/download/v$v/mtr-$v.tar.gz" \
      "https://github.com/traviscross/mtr/archive/refs/tags/v$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build mtr FAILED download"; return 1; }
  rpm_build mtr mtr.spec "$v" "$SRC_FILE"
}
pkg_netsnmp() {
  local cands v ok=0
  if [ "$FAMILY" = "el7" ]; then cands="5.7.2 5.9.4"; else cands="5.9.4 5.9.3 5.8"; fi
  for v in $cands; do
    resolve_src "net-snmp-$v.tar.gz" \
      "https://downloads.sourceforge.net/project/net-snmp/net-snmp/$v/net-snmp-$v.tar.gz" \
      "https://sourceforge.net/projects/net-snmp/files/net-snmp/$v/net-snmp-$v.tar.gz/download" \
      "https://github.com/net-snmp/net-snmp/archive/refs/tags/v$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build net-snmp-clients FAILED download"; return 1; }
  rpm_build net-snmp-clients net-snmp-clients.spec "$v" "$SRC_FILE"
}
pkg_traceroute() {
  local v ok=0
  for v in 2.1.6 2.1.5 2.1.4; do
    resolve_src "traceroute-$v.tar.gz" \
      "https://sourceforge.net/projects/traceroute/files/traceroute/traceroute-$v/traceroute-$v.tar.gz/download" \
      "https://downloads.sourceforge.net/project/traceroute/traceroute/traceroute-$v/traceroute-$v.tar.gz" \
      "https://sourceforge.net/projects/traceroute/files/traceroute/$v/traceroute-$v.tar.gz/download" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build traceroute FAILED download"; return 1; }
  rpm_build traceroute traceroute.spec "$v" "$SRC_FILE"
}
pkg_tcpdump() {
  local v ok=0
  for v in 4.99.6 4.99.5 4.99.4; do
    resolve_src "tcpdump-$v.tar.gz" \
      "https://www.tcpdump.org/release/tcpdump-$v.tar.gz" \
      "https://github.com/the-tcpdump-group/tcpdump/archive/refs/tags/tcpdump-$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build tcpdump FAILED download"; return 1; }
  rpm_build tcpdump tcpdump.spec "$v" "$SRC_FILE"
}
pkg_iperf3() {
  local v ok=0
  for v in 3.22.2 3.17.1 3.16; do
    resolve_src "iperf-$v.tar.gz" \
      "https://downloads.es.net/pub/iperf/iperf-$v.tar.gz" \
      "https://github.com/esnet/iperf/archive/refs/tags/$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build iperf3 FAILED download"; return 1; }
  rpm_build iperf3 iperf3.spec "$v" "$SRC_FILE"
}
pkg_hping3() {
  local ok=0
  for u in "https://www.hping.org/hping3-20051105.tar.gz" \
           "http://www.hping.org/hping3-20051105.tar.gz" \
           "https://github.com/antirez/hping/archive/refs/heads/master.tar.gz"; do
    resolve_src "hping3-20051105.tar.gz" "$u" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build hping3 FAILED download"; return 1; }
  rpm_build hping3 hping3.spec "3.0.0" "$SRC_FILE" "20051105"
}
pkg_nmap() {
  local v ok=0
  for v in 7.98 7.97 7.96 7.95 7.94 7.93; do
    resolve_src "nmap-$v.tar.bz2" \
      "https://nmap.org/dist/nmap-$v.tar.bz2" \
      "https://nmap.org/dist/nmap-$v.tgz" && { ok=1; break; }
    resolve_src "nmap-$v.tar.gz" \
      "https://github.com/nmap/nmap/archive/refs/tags/nmap-$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "build nmap FAILED download"; return 1; }
  rpm_build nmap nmap.spec "$v" "$SRC_FILE"
}

# 源里没下到的工具 -> 源码编译（同名工具的任一包缺失即补）
build_missing() {
  local need_tools=() t
  for t in fping mtr traceroute tcpdump iperf3 hping3 nmap; do
    grep -q "^download $t OK" "$STATUS" || need_tools+=("$t")
  done
  if grep -q "^download net-snmp-utils OK" "$STATUS"; then :; else need_tools+=("net-snmp"); fi
  # nmap-ncat 缺失时也补 nmap 源码构建
  grep -q "^download nmap-ncat OK" "$STATUS" || { case " ${need_tools[*]-} " in *" nmap "*) : ;; *) need_tools+=("nmap");; esac; }

  if [ "${#need_tools[@]}" -eq 0 ]; then
    log "所有工具都已在源内命中，无需编译"
    return 0
  fi
  log "== 阶段二：以下工具源内没有，改从源码编译: ${need_tools[*]} =="
  log "  安装编译工具链（只在需要编译时安装）"
  bash /w/scripts/toolchain.sh >>"$LOG" 2>&1 || log "  WARN 工具链安装不完整"
  case " ${need_tools[*]-} " in
    *" tcpdump "*|*" hping3 "*|*" nmap "*) build_libpcap || true ;;
  esac
  local x
  for x in "${need_tools[@]}"; do
    case "$x" in
      fping) pkg_fping || true ;;
      mtr) pkg_mtr || true ;;
      net-snmp) pkg_netsnmp || true ;;
      traceroute) pkg_traceroute || true ;;
      tcpdump) pkg_tcpdump || true ;;
      iperf3) pkg_iperf3 || true ;;
      hping3) pkg_hping3 || true ;;
      nmap) pkg_nmap || true ;;
    esac
  done
}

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
collect_from_repo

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
  if ls "$OUT"/*.rpm >/dev/null 2>&1; then
    if ! rpm -ivh --replacepkgs "$OUT"/*.rpm >/dev/null 2>&1; then
      echo "  MISS RPM 安装预检失败（依赖未满足或包冲突）"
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
  if ! grep -q "^download $p OK" "$STATUS"; then
    log "FAIL 必需工具包未下载: $p"
    missing=1
  fi
done
if ! grep -q '^download nmap-ncat OK' "$STATUS" && ! grep -q '^download nmap-ncat PROVIDED_BY_NMAP$' "$STATUS"; then
  log "FAIL ncat 未下载且未确认由 nmap 提供"
  missing=1
fi

if [ "$missing" -ne 0 ] || grep -q FAILED "$STATUS" || grep -q MISSING "$STATUS" || grep -q '^  MISS ' "$OUT/SMOKE-TEST.txt"; then
  exit 1
fi
exit 0
