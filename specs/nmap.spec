%global srcver %{?srcver}%{!?srcver:7.95}
%global _unpackaged_files_terminate_build 0

Name:           nmap
Version:        %{srcver}
Release:        1.nt%{?dist}
Summary:        Network exploration tool and port scanner (with ncat / nping)
License:        NPSL AND GPL-2.0-or-later AND BSD-3-Clause
URL:            https://nmap.org/
Source0:        %{?srcfile}%{!?srcfile:nmap-%{srcver}.tar.bz2}
BuildRequires:  gcc, gcc-c++, make, openssl-devel, zlib-devel
Requires:       openssl-libs

%description
nmap 是端口扫描与网络探测工具；同一源码树还构建出 ncat（现代 netcat）与
nping（报文生成/探测）。安装到 /usr/local，与发行版自带包互不冲突，
除系统基础库 openssl-libs 外不依赖其它包（libpcap/liblua/libpcre/libssh2
等尽量使用源码树内置版本静态链接）。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:nmap-%{srcver}}
if [ ! -x ./configure ]; then
  autoreconf -fiv 2>/dev/null || true
fi

%build
./configure --prefix=/usr/local \
  --with-libpcap=/opt/nettools/libpcap \
  --with-libpcre=included --with-liblua=included --with-libdnet=included \
  --with-libssh2=included --with-libz=included \
  --with-openssl=/usr --without-nmap-update || \
./configure --prefix=/usr/local \
  --with-libpcap=/opt/nettools/libpcap --with-openssl=/usr \
  --without-nmap-update || \
./configure --prefix=/usr/local --with-openssl=/usr
make %{?_smp_mflags}

%install
make install DESTDIR=%{buildroot}

%files
/usr/local/bin/nmap
/usr/local/share/nmap

%package ncat
Summary:        Ncat - netcat for the 21st century
License:        NPSL

%description ncat
ncat 是 nmap 项目维护的现代 netcat，支持 TCP/UDP、SSL、代理与端口转发。

%files ncat
/usr/local/bin/ncat

%package nping
Summary:        Nping - packet generation and response analysis tool
License:        NPSL

%description nping
nping 可构造并发送 TCP/UDP/ICMP/ARP 报文，用于延迟与响应分析。

%files nping
/usr/local/bin/nping

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（源码构建，安装到 /usr/local）
