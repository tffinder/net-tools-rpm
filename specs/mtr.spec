%global srcver %{?srcver}%{!?srcver:0.95}
%global _unpackaged_files_terminate_build 0

Name:           mtr
Version:        %{srcver}
Release:        1.nt%{?dist}
Summary:        Network diagnostic tool combining traceroute and ping
License:        GPL-2.0-only
URL:            https://github.com/traviscross/mtr
Source0:        %{?srcfile}%{!?srcfile:mtr-%{srcver}.tar.gz}
BuildRequires:  gcc, make, ncurses-devel, autoconf, automake, libtool

%description
mtr 把 traceroute 与 ping 合并为一个工具，实时显示每一跳的延迟与丢包，
是链路质量与路由测试最常用的命令之一。安装到 /usr/local/bin。
mtr-packet 辅助程序带 setuid 位（traceroute 需要 raw socket 权限）。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:mtr-%{srcver}}
if [ ! -x ./configure ]; then
  autoreconf -fiv 2>/dev/null || true
fi

%build
# gcc 4.8 (el7) 默认 gnu89，mtr 0.9x 需要 C99
export CFLAGS="-O2 -g -std=gnu99"
export CXXFLAGS="-O2 -g -std=gnu++11"
./configure --prefix=/usr/local --without-gtk --without-jansson || \
./configure --prefix=/usr/local --without-gtk || \
./configure --prefix=/usr/local
make %{?_smp_mflags}

%install
install -D -m 0755 mtr %{buildroot}/usr/local/bin/mtr
install -D -m 4755 mtr-packet %{buildroot}/usr/local/bin/mtr-packet

%files
/usr/local/bin/mtr
%attr(4755,root,root) /usr/local/bin/mtr-packet

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（源码构建，安装到 /usr/local）
