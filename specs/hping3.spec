%global srcdate %{?srcdate}%{!?srcdate:20051105}
%global _unpackaged_files_terminate_build 0

Name:           hping3
Version:        3.0.0
Release:        0.1.%{srcdate}.nt%{?dist}
Summary:        Command-line TCP/IP packet assembler and analyzer
License:        GPL-2.0-or-later
URL:            http://www.hping.org/
Source0:        %{?srcfile}%{!?srcfile:hping3-%{srcdate}.tar.gz}
BuildRequires:  gcc, make

%description
hping3 可以构造并发送自定义 TCP/UDP/ICMP 报文，常用于防火墙规则验证、
端口连通性测试、MTU/分片与路径探测。安装到 /usr/local/bin，
libpcap 静态链接，与发行版自带包互不冲突。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:hping3-%{srcdate}}
# 兼容现代 gcc/glibc：补齐隐式声明的头文件
for f in *.c; do
  grep -q '#include <string.h>' "$f" 2>/dev/null || sed -i '1i #include <string.h>' "$f" 2>/dev/null || true
done
# hping3 直接 include <net/bpf.h>，而现代 libpcap 只提供 pcap/bpf.h，这里做个转发头
mkdir -p _compat/net
echo '#include <pcap/bpf.h>' > _compat/net/bpf.h

%build
export CPATH="$(pwd)/_compat:/opt/nettools/libpcap/include${CPATH:+:$CPATH}"
export LIBRARY_PATH="/opt/nettools/libpcap/lib${LIBRARY_PATH:+:$LIBRARY_PATH}"
export CFLAGS="-O2 -g -D_GNU_SOURCE -I$(pwd)/_compat -I/opt/nettools/libpcap/include"
export LDFLAGS="-L/opt/nettools/libpcap/lib"
# hping3 自带的 configure 是二十年前的手写脚本，现代 shell 下常报错，失败也不影响 Makefile 构建
./configure --prefix=/usr/local >/dev/null 2>&1 || true
# hping3 的可选 Tcl 脚本支持会强链 -ltcl；本项目不带 Tcl 依赖，这里摘掉
for f in Makefile Makefile.inc Make.inc config.h; do
  [ -f "$f" ] && sed -i -e 's/[[:space:]]-ltcl\b//g' -e 's/^\(USE_TCL[[:space:]]*=\).*/\1/' "$f"
done
grep -rn 'ltcl' . --include='Makefile*' 2>/dev/null | head -5 || true
make %{?_smp_mflags} || make %{?_smp_mflags} CFLAGS="-O2 -D_GNU_SOURCE -I$(pwd)/_compat -I/opt/nettools/libpcap/include"

%install
install -D -m 0755 hping3 %{buildroot}/usr/local/bin/hping3

%files
/usr/local/bin/hping3

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - 3.0.0-0.1.%{srcdate}.nt
- 初始打包（libpcap 静态链接，安装到 /usr/local）
