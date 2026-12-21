# net-tools-rpm

网络测试 / 排障命令的 RPM 包，覆盖 **CentOS 7**、**CTYunOS 2.0.1**、**银河麒麟 V10**，每种系统都给 **x86_64** 与 **aarch64** 两套。

全部由 GitHub Actions 用公开基础镜像构建（原生 x86_64 / arm64 runner），不依赖任何内网机器，任何人 fork 后都能复现。

```
rpms/
├── centos7/          x86_64/  aarch64/
├── ctyunos2.0.1/     x86_64/  aarch64/
└── kylin-v10/        x86_64/  aarch64/
        ├── *.rpm                # 可直接安装的二进制包
        ├── BUILD-INFO.txt       # 该平台的构建结果摘要
        └── DEPENDENCIES.txt     # 每个包的运行时依赖（rpm -qpR）
```

> 按需求只提供 **RPM 文件 + 安装说明**，不生成 repodata / 离线依赖包。

---

## 一、包内的命令

| 包名 | 提供的命令 | 说明 |
| --- | --- | --- |
| `net-snmp-clients` | `snmpwalk` `snmpget` `snmpgetnext` `snmpbulkwalk` `snmpbulkget` `snmpset` `snmptrap` `snmpinform` `snmpstatus` `snmpdf` `snmptranslate` `snmptable` `snmpdelta` `snmpusm` `snmpvacm` | 只打**客户端**，libnetsnmp 静态链接进二进制；不会替换系统 `net-snmp-libs`，也不碰 `snmpd` |
| `fping` | `fping` `fping6` | 批量 ICMP 探测，丢包/延迟测试 |
| `mtr` | `mtr` `mtr-packet` | traceroute + ping 合体；`mtr-packet` 带 setuid 位 |
| `traceroute` | `traceroute` `traceroute6` | 路由跟踪 |
| `tcpdump` | `tcpdump` | 抓包；libpcap 已静态链接 |
| `iperf3` | `iperf3` | 带宽 / 抖动 / 丢包测试 |
| `hping3` | `hping3` | 自定义 TCP/UDP/ICMP 报文，防火墙与端口探测 |
| `nmap` | `nmap` | 端口扫描；P.S. 源码树内置 liblua/libpcre/libssh2 等 |
| `nmap-ncat` | `ncat` | 现代 netcat（`nc` 的替代） |
| `nmap-nping` | `nping` | 报文构造与响应分析 |

**所有命令都安装在 `/usr/local/bin`**（默认 PATH 里 `/usr/local/bin` 优先于 `/usr/bin`），因此：

* 与发行版自带的同名包**不冲突**，随时 `rpm -e` 干净卸载；
* 系统里已有的 `traceroute` / `tcpdump` / `nmap` 不会被覆盖删除。

---

## 二、三个平台为什么这样构建

| 目标系统 | glibc | 构建基线（容器） | 说明 |
| --- | --- | --- | --- |
| CentOS 7 | 2.17 | `centos:7` + `vault.centos.org` | el7 线，最低 glibc，兼容性最好 |
| CTYunOS 2.0.1 | 2.28 | `openEuler 20.03 LTS SP4` | CTYunOS 基于 openEuler 20.03 LTS，用同一 LTS 官方 docker img 构建，依赖名/版本与 CTYunOS 一致 |
| 银河麒麟 V10 | 2.28 | `AlmaLinux 8` | 麒麟 V10 服务器版是 glibc 2.28（el8 一代）用户态，用 el8 基线构建 |

> 麒麟 V10 SP1 / SP2 / SP3 均为 glibc 2.28，同一套包通用。

---

## 三、安装

### 1. 把对应目录的 RPM 传到目标机

```bash
# 以麒麟 V10 aarch64 为例，在能上网的机器上：
gh release download -R tffinder/net-tools-rpm ...   # 或直接 git clone 后 scp
scp rpms/kylin-v10/aarch64/*.rpm root@<目标机>:/tmp/nettools/
```

### 2. 目标机安装

```bash
cd /tmp/nettools
rpm -ivh *.rpm          # 首次安装
# 或只装需要的：
rpm -ivh fping-*.rpm mtr-*.rpm net-snmp-clients-*.rpm
```

已经装过旧版本时升级：

```bash
rpm -Uvh --replacepkgs *.rpm
```

### 3. 验证

```bash
which snmpwalk fping mtr traceroute tcpdump iperf3 hping3 nmap ncat nping
snmpwalk -V 2c -c public 127.0.0.1 system
fping -c 3 -e 223.5.5.5
mtr -rwc 10 223.5.5.5
```

---

## 四、依赖情况

这些包都是"自包含"设计，**不需要装 EPEL，也不需要额外的第三方库**。运行时只用到目标系统自带的基础库：

| 包 | 运行时依赖 |
| --- | --- |
| fping / traceroute / iperf3 | 仅 glibc |
| tcpdump / hping3 | 仅 glibc（libpcap 已静态链接进去） |
| mtr | glibc + `ncurses-libs`（所有目标系统默认自带） |
| net-snmp-clients | glibc + `openssl-libs`（libcrypto，系统自带） |
| nmap / nmap-ncat / nmap-nping | glibc + `openssl-libs`（必要时 zlib） |

每个平台目录下的 `DEPENDENCIES.txt` 是构建时用 `rpm -qpR` 导出的真实依赖清单，可直接查。

若目标是最小化安装且确实缺库：

```bash
yum install -y ncurses-libs openssl-libs     # CentOS 7
dnf install -y ncurses-libs openssl-libs     # CTYunOS / 麒麟
```

---

## 五、使用注意

* `tcpdump`、`hping3`、`nmap` 的原始套接字操作需要 root（或用 `setcap cap_net_raw,cap_net_admin+eip /usr/local/bin/tcpdump`）。
* `mtr` 依赖 `mtr-packet` 的 setuid 位（包内已设 4755）；若被安全策略清除，用 root 运行 `mtr` 或重新 `chmod u+s /usr/local/bin/mtr-packet`。
* `net-snmp-clients` 不带 MIB 文件：`snmpwalk` 默认输出数字 OID。需要符号名时，装系统的 `net-snmp-libs`（提供 `/usr/share/snmp/mibs`）后执行 `MIBS=ALL snmpwalk ...`，或用 `-m +XXX-MIB` 指定 MIB。
* 麒麟 / CTYunOS 若开启了强制签名校验，安装时加 `--nogpgcheck` 或先 `rpm --import` 自己的密钥（本仓库的包未签名）。

---

## 六、自己构建（可复现）

```bash
git clone https://github.com/tffinder/net-tools-rpm.git
cd net-tools-rpm
gh workflow run build-rpms.yml            # 全平台
gh workflow run build-rpms.yml -f targets=kylin-v10-x86_64   # 只跑一个目标
```

流程：`scripts/build.sh` 在基线容器里跑 → `scripts/repo-setup.sh` 配源装工具链 → 下载各上游源码 → `rpmbuild -bb specs/*.spec` → 收集 RPM 与依赖清单 → workflow 把产物提交进 `rpms/`。

新增工具：往 `specs/` 放一个 spec，在 `scripts/build.sh` 里加个 `pkg_xxx` 函数和候选下载地址即可。

各组件版本在 `scripts/build.sh` 里按候选列表顺序探测（新版取不到会自动回退到旧版），实际使用版本见 `BUILD-INFO.txt`。

---

## 七、许可

本仓库的 spec 与脚本：MIT。
各 RPM 内的软件遵循其上游许可（fping: BSD-2-Clause；mtr/traceroute/hping3: GPL；net-snmp: BSD-3-Clause；tcpdump: BSD-3-Clause；iperf3: BSD-3-Clause；nmap: NPSL/GPL）。