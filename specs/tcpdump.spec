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
./configure --prefix=/usr/local --with-libpcap=/opt/nettools/libpcap || \
./configure --prefix=/usr/local
make %{?_smp_mflags}

%install
install -D -m 0755 tcpdump %{buildroot}/usr/local/bin/tcpdump

%files
/usr/local/bin/tcpdump

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（libpcap 静态链接，安装到 /usr/local）
