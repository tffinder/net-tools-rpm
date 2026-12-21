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

%build
CPATH=/opt/nettools/libpcap/include:${CPATH:-} \
LIBRARY_PATH=/opt/nettools/libpcap/lib:${LIBRARY_PATH:-} \
./configure --prefix=/usr/local || CPATH=/opt/nettools/libpcap/include ./configure
make %{?_smp_mflags}

%install
install -D -m 0755 hping3 %{buildroot}/usr/local/bin/hping3

%files
/usr/local/bin/hping3

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - 3.0.0-0.1.%{srcdate}.nt
- 初始打包（libpcap 静态链接，安装到 /usr/local）
