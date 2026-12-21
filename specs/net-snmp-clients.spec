%global srcver %{?srcver}%{!?srcver:5.9.4}
%global _unpackaged_files_terminate_build 0

Name:           net-snmp-clients
Version:        %{srcver}
Release:        1.nt%{?dist}
Summary:        net-snmp command line clients: snmpwalk, snmpget, snmptrap ...
License:        BSD-3-Clause
URL:            http://www.net-snmp.org/
Source0:        %{?srcfile}%{!?srcfile:net-snmp-%{srcver}.tar.gz}
BuildRequires:  gcc, make, perl, openssl-devel, autoconf, automake, libtool
Requires:       openssl-libs

%description
本包提供 net-snmp 的命令行客户端（snmpwalk / snmpget / snmpgetnext /
snmpbulkwalk / snmpbulkget / snmpset / snmptrap / snmpinform / snmpstatus /
snmpdf / snmptranslate / snmptable / snmpdelta / snmpusm / snmpvacm）。

与发行版的 net-snmp-utils 不同，本包只打客户端命令、并把 libnetsnmp 静态
链接进二进制，因此不会替换或影响系统自带的 net-snmp-libs / snmpd；
安装到 /usr/local/bin。运行时只依赖系统基础库 openssl-libs（libcrypto）。

%prep
%setup -q -n %{?srcdir}%{!?srcdir:net-snmp-%{srcver}}
if [ ! -x ./configure ]; then
  autoreconf -fiv 2>/dev/null || true
fi

%build
./configure --prefix=/usr/local \
  --disable-shared --enable-static \
  --with-defaults \
  --disable-embedded-perl --without-perl-modules \
  --with-openssl=/usr || \
./configure --prefix=/usr/local \
  --disable-shared --enable-static \
  --with-defaults --without-perl-modules --with-openssl=/usr
make %{?_smp_mflags}

%install
mkdir -p %{buildroot}/usr/local/bin
for b in snmpwalk snmpget snmpgetnext snmpbulkwalk snmpbulkget snmpset \
         snmptrap snmpinform snmpstatus snmpdf snmptranslate snmptable \
         snmpdelta snmpusm snmpvacm ; do
  if [ -x "apps/$b" ]; then
    install -m 0755 "apps/$b" "%{buildroot}/usr/local/bin/$b"
  elif [ -x "apps/.libs/$b" ]; then
    install -m 0755 "apps/.libs/$b" "%{buildroot}/usr/local/bin/$b"
  fi
done
# 有些版本里 snmpinform / snmpgetnext 是同一二进制的别名，未单独生成就补符号链接
[ -e %{buildroot}/usr/local/bin/snmpinform ] || ln -sf snmptrap %{buildroot}/usr/local/bin/snmpinform
[ -e %{buildroot}/usr/local/bin/snmpgetnext ] || ln -sf snmpget %{buildroot}/usr/local/bin/snmpgetnext

%files
/usr/local/bin/snmpwalk
/usr/local/bin/snmpget
/usr/local/bin/snmpgetnext
/usr/local/bin/snmpbulkwalk
/usr/local/bin/snmpbulkget
/usr/local/bin/snmpset
/usr/local/bin/snmptrap
/usr/local/bin/snmpinform
/usr/local/bin/snmpstatus
/usr/local/bin/snmpdf
/usr/local/bin/snmptranslate
/usr/local/bin/snmptable
/usr/local/bin/snmpdelta
/usr/local/bin/snmpusm
/usr/local/bin/snmpvacm

%changelog
* Thu Dec 18 2025 net-tools-rpm <noreply@github.com> - %{version}-1.nt
- 初始打包（客户端静态链接，安装到 /usr/local）
