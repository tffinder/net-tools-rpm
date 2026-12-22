# net-tools-rpm

网络测试 / 排障命令的 RPM 包，覆盖 **CentOS 7**、**CTYunOS 2.0.1**、**银河麒麟 V10**，每种系统都给 **x86_64** 与 **aarch64** 两套。

做法：**GitHub Actions 只从公开 yum/dnf 源下载现成 RPM，并解析下载依赖；不会从源码编译。** 原生源优先，缺包时使用的 EL8 兼容兜底会在清单中标记。全部在 GitHub 托管 runner 上完成，不依赖任何内网机器。

```
rpms/
├── centos7/          x86_64/  aarch64/
├── ctyunos2.0.1/     x86_64/  aarch64/
└── kylin-v10/        x86_64/  aarch64/
        ├── *.rpm             # 工具及候选依赖，按需选择，不要整目录安装
        ├── MANIFEST.txt      # 每个包的下载来源或源内缺失记录
        ├── BUILD-INFO.txt    # 该平台的构建结果
        ├── DEPENDENCIES.txt  # rpm -qpR 导出的依赖清单
        ├── SMOKE-TEST.txt    # 装进容器后逐条命令实测的版本输出
        └── INDEX.md          # 汇总索引（在 rpms/INDEX.md）
```

---

## 一、包与命令

| 包名 | 提供的命令 |
| --- | --- |
| `net-snmp-utils` | `snmpwalk` `snmpget` `snmpgetnext` `snmpbulkwalk` `snmpset` `snmptrap` `snmpstatus` `snmpdf` `snmptranslate` `snmptable` … |
| `fping` | `fping` `fping6` |
| `mtr` | `mtr` |
| `traceroute` | `traceroute` `traceroute6` |
| `tcpdump` | `tcpdump` |
| `iperf3` | `iperf3` |
| `hping3` | `hping3` |
| `nmap` / `nmap-ncat` | `nmap` / `ncat`（有的源里 ncat 属于 nmap 单独的包） |

### 按命令选择安装包（不用整目录全装）

| 要用的命令 | 需要选择的顶层RPM包 | 麒麟V10 ARM当前RPM文件 | 额外依赖说明 |
| --- | --- | --- | --- |
| `fping` | `fping` | `fping-4.2-2.el8.aarch64.rpm`（EL8兼容兜底） | 通常只依赖系统基础运行库（glibc）；不需要安装 `mtr`、`nmap` 等其他工具包。 |
| `snmpwalk` | `net-snmp-utils` | `net-snmp-utils-5.8-33.el8_10.aarch64.rpm`（EL8兼容兜底） | 还需要匹配版本的 `net-snmp-libs` 和 `openssl-libs`。用目标机的 `dnf` / `yum` 安装时让包管理器解析依赖；不要把不同来源、不同版本的 `net-snmp-libs` 混装。 |
| `nc` / `ncat` | `nmap-ncat` | `nmap-ncat-7.92-2.el8_10.aarch64.rpm`（EL8兼容兜底） | 只要 `nc` 时不需要安装完整 `nmap`。该RPM含 `/usr/bin/nc` 和 `/usr/bin/ncat`，运行依赖包括 `libpcap`、`openssl-libs`；其他平台若清单写明由 `nmap` 提供，再按清单选 `nmap`。 |
| `mtr` | `mtr` | `mtr-0.93-2.p01.ky10.aarch64.rpm`（麒麟源） | 主要运行库包有 `ncurses-libs`、`gtk2`、`glib2`、`gdk-pixbuf2`、`atk`、`pango`、`cairo`、`fontconfig`、`freetype`及其递归依赖。即使只用命令行，这个RPM的GTK依赖也不能忽略；不需要另装fping或traceroute。 |

麒麟V10 ARM当前产物的来源需特别注意：`mtr` 是麒麟源包；`fping`、`nmap-ncat` 和 `net-snmp-utils` 是EL8兼容兜底包，详情见该目录的 `MANIFEST.txt`。其中兜底的 `net-snmp-utils-5.8-33.el8_10.aarch64.rpm` 要求配套的 `net-snmp-libs-5.8-33.el8_10.aarch64.rpm`（同为EL8兼容包）；目录内另有麒麟原生5.9版库，**不要对整个目录执行通配安装，也不要随意混配这两个版本**。兜底SNMP包尚未在麒麟V10实机验证，部署前先核对目标机已安装库及依赖事务。

默认会解析工具包的完整依赖闭包，包含构建容器中已经安装的运行库；只剔除目标系统必备的基础包（如glibc、systemd、bash、rpm）。RPM包的实际依赖见每个平台目录的 `DEPENDENCIES.txt`。CI会在构建容器中逐个注册缺失的依赖RPM和工具RPM（`rpm --nodeps`），再运行命令版本冒烟测试，以确认程序及其动态库可加载；这**不是**目标机上的RPM依赖事务解析或实机兼容性证明。部署时仍应在目标机使用自己的公开源执行 `yum localinstall` / `dnf localinstall` 验证。

---

## 二、包从哪来

| 目标系统 | 使用的源 | 说明 |
| --- | --- | --- |
| CentOS 7 x86_64 | `vault.centos.org/7.9.2009`（base/updates/extras）+ `archives.fedoraproject.org` EPEL 7 | EPEL7 提供 fping / mtr / iperf3 / hping3 / nmap-ncat |
| CentOS 7 aarch64 | `vault.centos.org/altarch/7.9.2009` + EPEL 7 aarch64 | 同上 |
| CTYunOS 2.0.1 | `repo.ctyun.cn/hostos/ctyunos-2.0.1`（everything / update） | 原生公开源优先；某架构缺包时才用公开 EL8 兼容源补齐，实际来源写入 `MANIFEST.txt` |
| 银河麒麟 V10 | `updates.kylinos.cn/NS/V10/V10SP3`（官方 base / updates）+ EPEL 8 | 麒麟官方源优先，EPEL 8 与公开 EL8 兼容源只补缺包；来源会在 `MANIFEST.txt` 中注明 |

> 当前麒麟源按 V10SP3 配置。若目标机是 SP1/SP2，请先核对包依赖；需要时可将 Actions 源分支改成对应 SP。

---

## 三、安装

如果目标机能访问对应发行版的公开源，按需安装命令对应的**顶层包名**；`dnf` / `yum` 会自动拉取它们的依赖。CentOS 7使用 `yum`，CTYunOS / 麒麟使用 `dnf`：

```bash
yum install fping                   # 只要 fping
yum install net-snmp-utils          # 要 snmpwalk（随 net-snmp-utils 一起安装）
yum install nmap-ncat               # 要 nc / ncat，不必装 nmap
yum install mtr                     # 只要 mtr

# CTYunOS / 麒麟将 yum 换成 dnf，例如：
dnf install fping
dnf install net-snmp-utils  # 若目标源有此包；麒麟V10 ARM当前需看下方兜底说明
dnf install nmap-ncat
dnf install mtr
```

如果必须离线安装，才从对应平台目录挑选上表的RPM及其依赖；不要直接运行 `yum localinstall ./*.rpm` 或 `dnf localinstall ./*.rpm`，目录内是所有工具的合集，可能同时包含多个来源、多个版本的同名依赖。按 `MANIFEST.txt` 看来源、按 `DEPENDENCIES.txt` 看RPM声明依赖；兼容兜底包尤其要先检查版本匹配。确认包来源和容器冒烟结果可看 `MANIFEST.txt` 与 `SMOKE-TEST.txt`，后者不是目标机实测证明。

### 麒麟V10 ARM：本地RPM具体怎么选

以下按V10SP3的aarch64产物说明。**已安装且满足要求的系统库不用重装**；新增RPM的数量取决于目标机现状，不等于归档里的文件数量。先检查：

```bash
uname -m
rpm -q glibc openssl-libs libpcap ncurses-libs net-snmp-libs
```

架构应为 `aarch64`。在下载的RPM目录中，下面四组是**各自独立的选择**，只选需要的命令。先预演（`--assumeno`不会安装）；确认来源、依赖和事务内容正确后，再移除 `--assumeno` 执行安装：

```bash
# 只要fping：通常只需新增这个RPM，沿用系统glibc
sudo dnf --assumeno install ./fping-4.2-2.el8.aarch64.rpm

# 只要snmpwalk：客户端与库必须精确匹配；先阅读下方的版本警告
sudo dnf --assumeno install \
  ./net-snmp-utils-5.8-33.el8_10.aarch64.rpm \
  ./net-snmp-libs-5.8-33.el8_10.aarch64.rpm

# 只要nc/ncat：不用完整nmap；缺libpcap或OpenSSL库时让DNF补齐
sudo dnf --assumeno install ./nmap-ncat-7.92-2.el8_10.aarch64.rpm

# 只要mtr：这个麒麟原生包确实需要GTK等库，最小化系统可能缺较多依赖
sudo dnf --assumeno install ./mtr-0.93-2.p01.ky10.aarch64.rpm
```

**snmpwalk版本警告：**

- 当前客户端要求 `net-snmp-libs(aarch-64) = 1:5.8-33.el8_10`。若该精确版本已安装，只需选择客户端RPM，不用重复安装库。
- 若已安装麒麟原生5.9版或其他不匹配版本的SNMP库，不要用5.8兜底库强行覆盖/降级；应优先取得与目标麒麟库精确匹配的原生客户端。本仓库当前这份5.8客户端不能与5.9库随意搭配。
- 这对5.8RPM还要求OpenSSL 1.1运行库（`libssl.so.1.1`、`libcrypto.so.1.1`），配套的 `net-snmp-libs` 要求glibc提供 `GLIBC_2.28`。不满足时停止，不要为此强行替换麒麟基础库。
- 仅使用snmpwalk不需要SNMP服务端、`net-snmp-devel`，也不用启动本机snmpd服务。

**缺依赖时怎么补：**

1. 联网时优先用目标系统对应版本的原生源，让DNF解析缺少的库；已有且满足要求的库不重新安装。
2. 离线时，用 `dnf --disablerepo='*' --assumeno install ./具体文件.rpm ...` 预演，只传入上述选中的文件。根据缺失项从相同系统/SP/架构的公开源补入兼容依赖RPM，再将明确选定的文件加入命令。
3. 可用 `rpm -qpR ./具体文件.rpm` 查看完整要求，用 `rpm -q --whatprovides 'libpcap.so.1()(64bit)'` 等查询系统是否已有提供者。表中是主要运行库，不是固定的离线全量包清单。
4. 若事务需要降级、删除、更换关键系统包或出现冲突，停止。不要使用 `--nodeps`、`--force`、`--replacefiles`、`--allowerasing` 强装；CI的注册方式不是目标机安装方式。

**nc说明：**当前 `nmap-ncat` 的文件清单含 `nc` 和 `ncat`。检查已安装命令时用 `command -v nc ncat` 和 `rpm -qf "$(command -v nc)"`；检查尚未安装的本地RPM时用 `rpm -qpl ./nmap-ncat-具体版本.aarch64.rpm`。如果 `nc` 已由另一种netcat实现提供，不要强行覆盖；可直接使用 `ncat`。不同nc实现的选项并不完全相同。

安装后只验证自己选择的命令：

```bash
fping -v
snmpwalk -V
ncat --version
mtr --version
```

---

## 四、使用注意

* `tcpdump`、`hping3`、`nmap` 的原始套接字操作需要 root（或 `setcap cap_net_raw,cap_net_admin+eip $(which tcpdump)`）。
* `mtr` 需要 root，或给 `mtr` 加 setcap。
* RPM均是公开发行版仓库提供的原版包，不做源码编译或重打包；若使用AlmaLinux/EPEL兼容兜底，具体来源会写入 `MANIFEST.txt`，部署前请按目标发行版验证。

---

## 五、自己运行下载（可复现）

```bash
git clone https://github.com/tffinder/net-tools-rpm.git
cd net-tools-rpm
gh workflow run build-rpms.yml                                   # 全平台，只下载 RPM
gh workflow run build-rpms.yml -f targets=kylin-v10-x86_64       # 只跑一个目标
gh workflow run build-rpms.yml -f targets=ctyunos201-x86_64 -f deps=direct
```

| 输入 | 取值 | 含义 |
| --- | --- | --- |
| `targets` | `all` / 逗号分隔的 label | 只构建指定目标 |
| `deps` | `none` / `direct`（默认）/ `full` | 不带依赖 / 下载完整依赖闭包 / 下载完整依赖闭包（`direct` 与 `full` 当前行为相同） |

流程：`scripts/repo-setup.sh` 配置各目标的公开 yum/dnf 源 → `scripts/build.sh` 用 `yumdownloader`/`dnf download --resolve --alldeps` 下载现成 RPM 与完整依赖闭包 → 导出依赖、来源清单和命令冒烟测试 → workflow 仅在本次选择的所有目标必需包与检查通过后提交对应目录。构建容器的冒烟测试不是目标机实机依赖解析/兼容性证明；特别是EL8兼容兜底包，部署前应先在对应CTYunOS/麒麟版本用 `yum localinstall` / `dnf localinstall` 验证。源内不存在的必需包会让构建失败，不会源码编译，也不会以空结果覆盖已发布目录。

要加新工具：把包名加进 `scripts/build.sh` 的 `TOOL_PKGS`，并确认目标发行版公开源中存在对应架构 RPM。

---

## 六、许可

仓库里的脚本与 spec：MIT。
`rpms/` 下的 RPM 是各上游项目/发行版的原版二进制包，遵循其各自许可（GPL / BSD / NPSL 等），来源见 `MANIFEST.txt`。
