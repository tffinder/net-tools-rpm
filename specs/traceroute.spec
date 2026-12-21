%global srcver %{?srcver}%{!?srcver:2.1.5}
%global _unpackaged_files_terminate_build 0

Name:           traceroute
Version:        %{srcver}
Release:        1.nt%{?dist}
Summary:        Traces the route packets take to a network host
License:        GPL-2.0-or-later
URL:            https://traceroute.sourceforge.net/
Source0:        %{?srcfile}%{!?srcfile:traceroute-%{srcver}.tar.gz}
BuildRequires:  gcc, make

%description
traceroute 通过递增 TTL 跟踪报文到目标主机经过的路由，用于链路排查。
本包安装到 /usr/local/bin，与发行版自带包互不冲突。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:traceroute-%{srcver}}

%build
make %{?_smp_mflags}

%install
mkdir -p %{buildroot}/usr/local/bin
echo "traceroute: 构建目录=$(pwd)"; ls -l traceroute traceroute6 2>&1 || true
install -v -m 0755 traceroute %{buildroot}/usr/local/bin/traceroute
if [ -x traceroute6 ]; then
  install -v -m 0755 traceroute6 %{buildroot}/usr/local/bin/traceroute6
else
  ln -sf traceroute %{buildroot}/usr/local/bin/traceroute6
fi
echo "traceroute: 安装结果"; ls -l %{buildroot}/usr/local/bin

%files
/usr/local/bin/traceroute
/usr/local/bin/traceroute6

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（源码构建，安装到 /usr/local）
