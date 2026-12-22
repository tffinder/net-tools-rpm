# net-tools-rpm

网络测试 / 排障命令的 RPM 包，覆盖 **CentOS 7**、**CTYunOS 2.0.1**、**银河麒麟 V10**，每种系统都给 **x86_64** 与 **aarch64** 两套。

做法：**优先从各系统官方 yum 源直接下载现成 RPM（连同依赖一起解析下来）；只有官方源里确实没有的包，才从上游源码编译。** 全部在 GitHub Actions 的公开 runner + 公开镜像里完成，不依赖任何内网机器。

```
rpms/
├── centos7/          x86_64/  aarch64/
├── ctyunos2.0.1/     x86_64/  aarch64/
└── kylin-v10/        x86_64/  aarch64/
        ├── *.rpm             # 可直接安装的包（含依赖）
        ├── MANIFEST.txt      # 每个包的来源：来自哪个源，还是源码编译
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
| CTYunOS 2.0.1 | `repo.openeuler.org/openEuler-20.03-LTS-SP4`（OS / everything / update / EPOL） | CTYunOS 基于 openEuler 20.03 LTS，取同代官方包；同时探测 `mirrors.ctyun.cn` 的 CTYunOS 源 |
| 银河麒麟 V10 | AlmaLinux 8（baseos/appstream/extras/powertools）+ EPEL 8 | 麒麟 V10 服务器版是 glibc 2.28（el8 一代）用户态；同时探测 `update.cs2c.com.cn` 麒麟公开源 |

> 麒麟 V10 SP1 / SP2 / SP3 均为 glibc 2.28，可通用。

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

## 五、自己构建 / 调整范围（可复现）

```bash
git clone https://github.com/tffinder/net-tools-rpm.git
cd net-tools-rpm
gh workflow run build-rpms.yml                                   # 全平台，下载优先
gh workflow run build-rpms.yml -f targets=kylin-v10-x86_64       # 只跑一个目标
gh workflow run build-rpms.yml -f mode=download -f deps=full     # 只下载 + 完整依赖闭包
gh workflow run build-rpms.yml -f mode=build                     # 全部从源码编译
```

| 输入 | 取值 | 含义 |
| --- | --- | --- |
| `targets` | `all` / 逗号分隔的 label | 只构建指定目标 |
| `mode` | `hybrid`（默认）/ `download` / `build` | 下载优先 / 只下载 / 只编译 |
| `deps` | `none` / `direct`（默认）/ `full` | 不带依赖 / 依赖闭包（剔除核心包）/ 完整闭包 |

流程：`scripts/repo-setup.sh` 配源 → `scripts/build.sh` 阶段一用 `yumdownloader`/`dnf download --resolve` 下载 → 阶段二对源内缺失的包调用 `scripts/toolchain.sh` 装编译链并用 `specs/*.spec` 编译 → 收集 RPM、导出依赖与冒烟测试 → workflow 把结果提交进 `rpms/`。

要加新工具：把包名加进 `scripts/build.sh` 的 `TOOL_PKGS`；若该包在官方源里没有，再加一个 `specs/xxx.spec` 和对应的 `pkg_xxx()` 即可。

---

## 六、许可

仓库里的脚本与 spec：MIT。
`rpms/` 下的 RPM 是各上游项目/发行版的原版二进制包，遵循其各自许可（GPL / BSD / NPSL 等），来源见 `MANIFEST.txt`。
