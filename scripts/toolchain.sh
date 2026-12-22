#!/usr/bin/env bash
# 只在确实需要从源码编译时调用：安装 rpmbuild/gcc 等编译工具链
set -u
if command -v dnf >/dev/null 2>&1; then PKG=dnf; else PKG=yum; fi
ESSENTIAL="rpm-build gcc gcc-c++ make perl flex bison"
EXTRA="ncurses-devel openssl-devel zlib-devel xz bzip2 tar patch which file autoconf automake libtool pkgconfig"
echo "[toolchain] 安装 $ESSENTIAL"
$PKG -y install $ESSENTIAL >/dev/null 2>&1 || true
for p in $ESSENTIAL $EXTRA; do
  rpm -q "$p" >/dev/null 2>&1 || $PKG -y install "$p" >/dev/null 2>&1 || echo "[toolchain] WARN 无法安装 $p"
done
echo "[toolchain] 结果: $(for c in rpmbuild gcc make perl flex bison; do command -v $c >/dev/null 2>&1 && printf '%s=ok ' $c || printf '%s=MISS ' $c; done)"
