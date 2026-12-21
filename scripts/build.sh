#!/usr/bin/env bash
# 在构建容器内运行：下载源码 -> rpmbuild -> 收集 RPM
# 环境变量: FAMILY(el7|el8|oe20)  ARCH(x86_64|aarch64)  OUT(默认 /w/dist)
set -u

FAMILY="${FAMILY:-el8}"
ARCH="${ARCH:-x86_64}"
OUT="${OUT:-/w/dist}"
SOURCES=/w/SOURCES
TOP=/w/rpmbuild
STAGE=/w/build

mkdir -p "$OUT" "$SOURCES" "$TOP"/{BUILD,BUILDROOT,RPMS,SRPMS} "$STAGE"
STATUS="$OUT/SUMMARY.txt"
LOG="$OUT/build.log"
: > "$STATUS"; : > "$LOG"

log()  { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*" | tee -a "$LOG"; }
note() { echo "$*" >> "$STATUS"; }

SRC_FILE=""; SRC_URL=""

resolve_src() {
  # $1: 保存的文件名（规范名）  其余: 候选 URL
  SRC_FILE="$1"; shift
  local u
  rm -f "$SOURCES/$SRC_FILE"
  for u in "$@"; do
    if curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 900 \
         -o "$SOURCES/$SRC_FILE.part" "$u" 2>>"$LOG"; then
      mv "$SOURCES/$SRC_FILE.part" "$SOURCES/$SRC_FILE"
      SRC_URL="$u"
      return 0
    fi
    rm -f "$SOURCES/$SRC_FILE.part"
  done
  SRC_URL=""
  return 1
}

srcdir_of() {
  tar -tf "$SOURCES/$1" 2>/dev/null | head -1 | cut -d/ -f1
}

rpm_build() {
  # $1 name  $2 spec  $3 version  $4 源码文件名  [$5 srcdate]
  local name="$1" spec="$2" ver="$3" file="$4" extra="${5:-}" srcdir plog
  srcdir="$(srcdir_of "$file")"
  if [ -z "$srcdir" ]; then
    log "FAIL $name: 无法识别源码目录（$file 解包失败）"
    note "$name $ver FAILED unpack"
    return 1
  fi
  log "==> $name $ver   (srcdir=$srcdir)"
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
    note "$name $ver OK  ($file)"
    cat "$plog" >> "$LOG"
    return 0
  fi
  log "    FAIL $name $ver"
  {
    echo "----- $name 失败：日志行数 $(wc -l < "$plog" | tr -d ' ') -----"
    echo "----- $name 失败：关键错误行 -----"
    grep -n -i -E 'error|错误|cannot|No such|not found|not available|No package|undefined reference|unrecognized|Failed|failed' "$plog" | head -30
    echo "----- $name 失败：日志开头 80 行（stderr 先于 stdout 落盘） -----"
    head -n 80 "$plog"
    echo "----- $name 失败：输出尾部 150 行 -----"
    tail -n 150 "$plog"
  } | sed 's/^/    | /' | tee -a "$LOG"
  note "$name $ver FAILED build"
  return 1
}

# ---------------------------------------------------------------- 内置 libpcap
# 只做静态库，供 tcpdump / hping3 / nmap 静态链接，不进仓库、不产生依赖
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
      echo "----- libpcap 失败：日志行数 $(wc -l < "$plog" | tr -d ' ') -----"
      echo "----- libpcap 失败：关键错误行 -----"
      grep -n -i -E 'error|错误|cannot|No such|not found|not available|undefined reference|unrecognized|Failed|failed' "$plog" | head -30
      echo "----- libpcap 失败：日志开头 80 行 -----"
      head -n 80 "$plog"
      echo "----- libpcap 失败：输出尾部 150 行 -----"
      tail -n 150 "$plog"
    } | sed 's/^/    | /' | tee -a "$LOG"
    note "libpcap $v FAILED build"
    return 1
  fi
}

# ------------------------------------------------------------------- 各软件包
pkg_fping() {
  local v ok=0
  for v in 5.6 5.5 5.4; do
    resolve_src "fping-$v.tar.gz" \
      "https://github.com/schweikert/fping/releases/download/v$v/fping-$v.tar.gz" \
      "https://github.com/schweikert/fping/archive/refs/tags/v$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "fping - FAILED download"; return 1; }
  rpm_build fping fping.spec "$v" "$SRC_FILE"
}

pkg_mtr() {
  local v ok=0
  for v in 0.96 0.95 0.94; do
    resolve_src "mtr-$v.tar.gz" \
      "https://github.com/traviscross/mtr/releases/download/v$v/mtr-$v.tar.gz" \
      "https://github.com/traviscross/mtr/archive/refs/tags/v$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "mtr - FAILED download"; return 1; }
  rpm_build mtr mtr.spec "$v" "$SRC_FILE"
}

pkg_netsnmp() {
  # el7 用 5.7.2（与 el7 时代一致，gcc 4.8 可编译）；el8/oe20 用 5.9.x
  local cands v ok=0
  if [ "$FAMILY" = "el7" ]; then cands="5.7.2 5.9.4"; else cands="5.9.4 5.9.3 5.8"; fi
  for v in $cands; do
    resolve_src "net-snmp-$v.tar.gz" \
      "https://downloads.sourceforge.net/project/net-snmp/net-snmp/$v/net-snmp-$v.tar.gz" \
      "https://sourceforge.net/projects/net-snmp/files/net-snmp/$v/net-snmp-$v.tar.gz/download" \
      "https://github.com/net-snmp/net-snmp/archive/refs/tags/v$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "net-snmp-clients - FAILED download"; return 1; }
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
  [ "$ok" = 1 ] || { note "traceroute - FAILED download"; return 1; }
  rpm_build traceroute traceroute.spec "$v" "$SRC_FILE"
}

pkg_tcpdump() {
  local v ok=0
  for v in 4.99.6 4.99.5 4.99.4; do
    resolve_src "tcpdump-$v.tar.gz" \
      "https://www.tcpdump.org/release/tcpdump-$v.tar.gz" \
      "https://github.com/the-tcpdump-group/tcpdump/archive/refs/tags/tcpdump-$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "tcpdump - FAILED download"; return 1; }
  rpm_build tcpdump tcpdump.spec "$v" "$SRC_FILE"
}

pkg_iperf3() {
  local v ok=0
  for v in 3.22.2 3.17.1 3.16; do
    resolve_src "iperf-$v.tar.gz" \
      "https://downloads.es.net/pub/iperf/iperf-$v.tar.gz" \
      "https://github.com/esnet/iperf/archive/refs/tags/$v.tar.gz" && { ok=1; break; }
  done
  [ "$ok" = 1 ] || { note "iperf3 - FAILED download"; return 1; }
  rpm_build iperf3 iperf3.spec "$v" "$SRC_FILE"
}

pkg_hping3() {
  local ok=0
  for u in "https://www.hping.org/hping3-20051105.tar.gz" \
           "http://www.hping.org/hping3-20051105.tar.gz" \
           "https://github.com/antirez/hping/archive/refs/heads/master.tar.gz"; do
    if resolve_src "hping3-20051105.tar.gz" "$u"; then ok=1; break; fi
  done
  [ "$ok" = 1 ] || { note "hping3 - FAILED download"; return 1; }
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
  [ "$ok" = 1 ] || { note "nmap - FAILED download"; return 1; }
  rpm_build nmap nmap.spec "$v" "$SRC_FILE"
}

# ----------------------------------------------------------------------- 主流程
log "==================== 构建开始 ===================="
log "family=$FAMILY arch=$ARCH 内核=$(uname -m) 发行版=$( . /etc/os-release 2>/dev/null; echo "${PRETTY_NAME:-unknown}" )"

if bash /w/scripts/repo-setup.sh "$FAMILY" "$ARCH" >>"$LOG" 2>&1; then
  log "软件源与工具链就绪"
else
  log "WARN 软件源/工具链安装存在问题，仍继续尝试"
  note "repo-setup WARN"
fi

build_libpcap || true
pkg_fping      || true
pkg_mtr        || true
pkg_netsnmp    || true
pkg_traceroute || true
pkg_tcpdump    || true
pkg_iperf3     || true
pkg_hping3     || true
pkg_nmap       || true

log "收集 RPM ..."
find "$TOP/RPMS" -type f -name '*.rpm' -exec cp -f {} "$OUT/" \;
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

log "==================== 构建结束 ===================="
{
  echo "=========== $FAMILY / $ARCH 构建结果 ==========="
  cat "$STATUS"
  echo "--- 产物 ---"
  ls -l "$OUT"/*.rpm 2>/dev/null || echo "(无)"
} | tee "$OUT/BUILD-INFO.txt"

# 有失败就以非 0 退出，便于 workflow 步骤标注（产物仍会照常上传）
grep -q FAILED "$STATUS" && exit 1 || exit 0
