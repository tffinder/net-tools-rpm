# net-tools-rpm

网络测试 / 排障命令的 RPM 包，覆盖 **CentOS 7**、**CTYunOS 2.0.1**、**银河麒麟 V10**，每种系统都给 **x86_64** 与 **aarch64** 两套。

做法：**GitHub Actions 只从公开 yum/dnf 源下载现成 RPM，并解析下载依赖；不会从源码编译。** 原生源优先，缺包时使用的 EL8 兼容兜底会在清单中标记。全部在 GitHub 托管 runner 上完成，不依赖任何内网机器。

```
rpms/
├── centos7/          x86_64/  aarch64/
├── ctyunos2.0.1/     x86_64/  aarch64/
└── kylin-v10/        x86_64/  aarch64/
        ├── *.rpm             # 可直接安装的包（含依赖）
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

依赖（`net-snmp-libs`、`libpcap`、`ncurses-libs`、`libtcl` 等）会按 `-f deps=direct` 的依赖闭包一并取回，并自动剔除目标机本来就自带的基础包（glibc、systemd、bash、rpm 等）。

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

把对应平台的整个目录拷到目标机，然后：

```bash
cd /path/to/rpms/kylin-v10/aarch64
rpm -ivh *.rpm                      # 一次性装齐（含依赖）
# 或者只装需要的：
rpm -ivh net-snmp-utils-*.rpm net-snmp-libs-*.rpm fping-*.rpm mtr-*.rpm
```

* 如果目标机已配好该系统自己的 yum/dnf 源，用 `yum install` / `dnf install` 装本目录里的包更省事：

```bash
yum localinstall ./*.rpm            # CentOS 7
dnf localinstall ./*.rpm            # CTYunOS / 麒麟
```

* 确认装了什么、版本是什么：见同目录的 `MANIFEST.txt` 与 `SMOKE-TEST.txt`（后者是本仓库 CI 里真实执行 `--version` 的输出）。

验证：

```bash
which snmpwalk fping mtr traceroute tcpdump iperf3 hping3 nmap ncat
snmpwalk -V
fping -c 3 223.5.5.5
mtr -rwc 10 223.5.5.5
```

---

## 四、使用注意

* `tcpdump`、`hping3`、`nmap` 的原始套接字操作需要 root（或 `setcap cap_net_raw,cap_net_admin+eip $(which tcpdump)`）。
* `mtr` 需要 root，或给 `mtr` 加 setcap。
* 这些包是**各发行版官方仓库的原版包**，没有改动、没有重打包，升级/校验行为与官方一致。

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
| `deps` | `none` / `direct`（默认）/ `full` | 不带依赖 / 下载未安装依赖 / 下载完整闭包（含构建容器中已安装的依赖；再剔除基础系统核心包） |

流程：`scripts/repo-setup.sh` 配置各目标的公开 yum/dnf 源 → `scripts/build.sh` 用 `yumdownloader`/`dnf download` 下载现成 RPM 与依赖 → 导出依赖、来源清单和冒烟测试 → workflow 仅在全部目标必需包与检查通过后提交进 `rpms/`。构建容器的冒烟测试不是目标机实机兼容性证明；对 EL8 兜底包，部署前应在对应 CTYunOS/麒麟版本上做安装验证。源内不存在的必需包会让构建失败，不会源码编译，也不会以空结果覆盖已发布目录。

要加新工具：把包名加进 `scripts/build.sh` 的 `TOOL_PKGS`，并确认目标发行版公开源中存在对应架构 RPM。

---

## 六、许可

仓库里的脚本与 spec：MIT。
`rpms/` 下的 RPM 是各上游项目/发行版的原版二进制包，遵循其各自许可（GPL / BSD / NPSL 等），来源见 `MANIFEST.txt`。
