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
# 2.1.x 解包后有个同名子目录 traceroute/，二进制在 traceroute/traceroute；
# 不同版本布局不一，这里逐个候选探测，避免把目录当成二进制安装
BIN=""
for c in traceroute/traceroute ./traceroute traceroute6/traceroute6 ; do
  if [ -f "$c" ] && [ ! -d "$c" ]; then BIN="$c"; break; fi
done
if [ -z "$BIN" ]; then
  echo "未找到 traceroute 二进制，候选如下："
  find . -maxdepth 2 -type f -name 'traceroute*' | head -20
  exit 1
fi
echo "选中二进制: $BIN"
cp -f "$BIN" %{buildroot}/usr/local/bin/traceroute
chmod 0755 %{buildroot}/usr/local/bin/traceroute
ln -sf traceroute %{buildroot}/usr/local/bin/traceroute6
ls -l %{buildroot}/usr/local/bin

%files
/usr/local/bin/traceroute
/usr/local/bin/traceroute6

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（源码构建，安装到 /usr/local）
