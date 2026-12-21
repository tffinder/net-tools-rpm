%global srcver %{?srcver}%{!?srcver:3.22.2}
%global _unpackaged_files_terminate_build 0

Name:           iperf3
Version:        %{srcver}
Release:        1.nt%{?dist}
Summary:        Network bandwidth measurement tool (TCP/UDP/SCTP)
License:        BSD-3-Clause
URL:            https://software.es.net/iperf/
Source0:        %{?srcfile}%{!?srcfile:iperf-%{srcver}.tar.gz}
BuildRequires:  gcc, make

%description
iperf3 用于测量链路带宽、抖动与丢包（服务端 iperf3 -s，客户端 iperf3 -c）。
本包把 libiperf 静态链接进二进制，安装到 /usr/local/bin，
与发行版自带包互不冲突。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:iperf-%{srcver}}
if [ ! -x ./configure ]; then
  autoreconf -fiv 2>/dev/null || true
fi

%build
./configure --prefix=/usr/local --disable-shared --enable-static || \
./configure --prefix=/usr/local
make %{?_smp_mflags}

%install
install -D -m 0755 src/iperf3 %{buildroot}/usr/local/bin/iperf3

%files
/usr/local/bin/iperf3

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（libiperf 静态链接，安装到 /usr/local）
