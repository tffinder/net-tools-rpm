%global srcver %{?srcver}%{!?srcver:4.99.5}
%global _unpackaged_files_terminate_build 0

Name:           tcpdump
Version:        %{srcver}
Release:        1.nt%{?dist}
Summary:        Command line packet analyzer
License:        BSD-3-Clause
URL:            https://www.tcpdump.org/
Source0:        %{?srcfile}%{!?srcfile:tcpdump-%{srcver}.tar.gz}
BuildRequires:  gcc, make

%description
tcpdump 抓取并解析网络报文，是最常用的抓包分析工具。
本包把 libpcap 静态链接进 tcpdump，因此不引入 libpcap 依赖；
安装到 /usr/local/bin，与发行版自带包互不冲突。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:tcpdump-%{srcver}}
if [ ! -x ./configure ]; then
  autoreconf -fiv 2>/dev/null || true
fi

%build
# tcpdump 的 configure 没有 --with-libpcap 选项，靠头文件/库搜索路径找到内置的静态 libpcap
export CPPFLAGS="-I/opt/nettools/libpcap/include ${CPPFLAGS:-}"
export LDFLAGS="-L/opt/nettools/libpcap/lib ${LDFLAGS:-}"
export PKG_CONFIG_PATH="/opt/nettools/libpcap/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
export PATH="/opt/nettools/libpcap/bin:$PATH"
./configure --prefix=/usr/local || \
./configure --prefix=/usr/local --with-system-libpcap || \
./configure --prefix=/usr/local --enable-pcap-lib=/opt/nettools/libpcap/lib
make %{?_smp_mflags}

%install
install -D -m 0755 tcpdump %{buildroot}/usr/local/bin/tcpdump

%files
/usr/local/bin/tcpdump

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（libpcap 静态链接，安装到 /usr/local）
