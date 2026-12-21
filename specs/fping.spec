%global srcver %{?srcver}%{!?srcver:5.6}
%global _unpackaged_files_terminate_build 0
# 全部安装到 /usr/local，避免与目标系统自带软件包发生文件冲突

Name:           fping
Version:        %{srcver}
Release:        1.nt%{?dist}
Summary:        High performance ICMP ping tool for many hosts at once
License:        BSD-2-Clause
URL:            https://fping.org/
Source0:        %{?srcfile}%{!?srcfile:fping-%{srcver}.tar.gz}
BuildRequires:  gcc, make, autoconf, automake, libtool

%description
fping 与 ping 类似但性能更高，可在一条命令里批量探测大量主机，
常用于网络连通性、丢包率与响应时间测试（fping -a -e host1 host2 ...）。
本包安装到 /usr/local/bin，与发行版自带包互不冲突。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:fping-%{srcver}}
if [ ! -x ./configure ]; then
  autoreconf -fiv 2>/dev/null || (aclocal 2>/dev/null; autoconf 2>/dev/null; automake --add-missing --copy 2>/dev/null) || true
fi

%build
./configure --prefix=/usr/local
make %{?_smp_mflags}

%install
install -D -m 0755 src/fping %{buildroot}/usr/local/bin/fping
ln -sf fping %{buildroot}/usr/local/bin/fping6

%files
/usr/local/bin/fping
/usr/local/bin/fping6

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（源码构建，安装到 /usr/local）
