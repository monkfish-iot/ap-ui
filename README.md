# AP-UI

**简体中文** / [English](README.en.md)

一套面向 OpenWrt 接入点（AP）的轻量、自包含 Web 管理界面。**完全不依赖 LuCI** — 没有 Lua、没有 LuCI 控制器、也不依赖 `luci-base` 的 UI。浏览器直接与 OpenWrt 原生的 `ubus` / `rpcd` JSON-RPC 总线通信，由一层极薄的 ucode 中间层（`mk.ap*` ubus 对象）负责所有特权操作。

> **文档网站**：[http://monkfish.cn](http://monkfish.cn) ｜ [AP-UI 独立文档页](http://monkfish.cn/apui/index.html)
>
> **配套组件**：[`MonkFish-UI`](https://github.com/monkfish-iot/MonkFish-UI)（云管理控制台）、[`xfrpc_loader`](https://github.com/monkfish-iot/xfrpc_loader)（设备端隧道守护进程）、[`webauthd`](https://github.com/monkfish-iot/webauthd)（Portal 认证守护进程）

| 项目 | 说明 |
|------|------|
| 语言 | ucode（后端插件）+ 纯静态 HTML/CSS/JS（前端） |
| 许可证 | Apache-2.0 |
| 架构 | 与架构无关（`PKGARCH:=all`），仅脚本与静态页面 |
| 依赖 | `rpcd`、`ucode`、`uhttpd`、`cgi-io`、`logd`（由包自动引入） |
| 不依赖 | `luci-*`、`nftables`、`iw`、`dnsmasq` |

## 架构

```text
浏览器 ──POST /ubus──▶ uhttpd ──▶ rpcd (JSON-RPC) ──▶ ucode 插件 (mk.ap*)
                                                        │
                                                        ├─▶ uci    （配置读写）
                                                        ├─▶ ubus   （system / network / log）
                                                        └─▶ 文件    （/proc、/sys、/tmp）
```

项目面向 overlay 空间极小的嵌入式 AP（可小至约 900 KB）：整个前端是纯静态 HTML + 少量 CSS/JS 资源，由 `uhttpd` 提供；后端是几 KB 的 ucode 脚本。

## 界面截图

| 运行信息 Dashboard | 无线信息 Wireless | 固件升级 Firmware |
| :---: | :---: | :---: |
| ![Dashboard](snapshots/index.png) | ![Wireless](snapshots/wifi.png) | ![Firmware](snapshots/firmware.png) |

| 在线用户 Online Users | 运行配置 WebAuthd Params |
| :---: | :---: |
| ![Online Users](snapshots/online_users.png) | ![WebAuthd Params](snapshots/running_config.png) |

## 功能

- **运行信息（Dashboard）** — 系统 / 板型 / 固件 KPI、内存占用、运行时长；上行口实时流量曲线（前端对 `/proc/net/dev` 差分采样，上行口由默认网关在网桥 FDB 中的落口自动定位）；各射频状态卡片；在线终端列表（`iwinfo assoclist`）。
- **网络设置** — `br-lan` 在 DHCP 客户端与静态 IPv4 之间切换，支持 IP / 前缀 / 网关 / DNS 编辑与校验；**60 秒自动回滚兜底**，防止远端配置错误导致设备失联。
- **无线信息** — 从 `uci wireless` + `network.wireless status` 读取射频与接口参数（只读），实时信道 / 发射功率 / 噪声 / 链路质量来自 `iwinfo`，并支持按需信道扫描。
- **云平台配置** — 设备侧 `xfrpc_loader` 的对接参数（域名 / IP / 端口 / 协议），保存后自动重启 `xfrpc_loader` 并联动 Portal / 健康检测的云地址。**密钥段不暴露**，仅读写 `main` 段。
- **Portal 认证信息（只读）** — `webauthd` 配置（基础 / Portal / RADIUS / 白名单四段）与运行状态（进程、ubus 对象、nginx 门户代理、监听端口）。密钥类选项仅回「是否已设置」。
- **Portal 在线用户** — 直接调用 `webauthd.session list_users`，支持分页与按会话 ID 强制下线。
- **WebAuthd 运行参数** — `/etc/config/webauthd` 全部分段与选项的只读展示（密钥脱敏）。
- **固件升级** — 拖拽上传 sysupgrade 镜像（经 `cgi-io` 落到 `/tmp/firmware.bin`）、镜像校验（`sysupgrade -T`）、md5/sha256，以及需显式输入 `FLASH` 的刷写确认。
- **系统日志** — `logd` 环形缓冲查看器，支持 全部 / 系统 / 认证 分页、级别过滤、关键字搜索、自动刷新，以及需输入 `CLEAR` 确认的重置。
- **登录 / 会话** — 复用 rpcd 自带的 `session` 对象，会话 id 存于 `localStorage`，失效自动跳转登录页。

## 目录结构

```text
ap-ui/
├── Makefile                                  OpenWrt 打包配方（自包含，整包可直接丢进 package/）
├── LICENSE                                   Apache-2.0
├── files/etc/uci-defaults/95-ap-ui           首启脚本（改写 /www/index.html 跳转页 + 重启 rpcd）
├── snapshots/                                本 README 的截图
└── src/                                      唯一载荷真源
    ├── www/                                  → /www/apui/        （静态前端）
    │   ├── login.html  index.html  network.html
    │   ├── wireless.html  upgrade.html  logs.html
    │   ├── cloud.html  portal-users.html  webauthd-params.html
    │   └── assets/{css,js,layout,webfonts}
    └── usr/share/rpcd/
        ├── ucode/*.uc                        → /usr/share/rpcd/ucode/   （mk.ap* ubus 对象）
        └── acl.d/*.json                      → /usr/share/rpcd/acl.d/   （角色定义）
```

## 依赖包

| 包 | 用途 |
| --- | --- |
| `uhttpd`、`uhttpd-mod-ubus` | HTTP 服务 + `/ubus` JSON-RPC 入口 |
| `rpcd`、`rpcd-mod-file`、`rpcd-mod-ucode`、`rpcd-mod-iwinfo` | RPC 守护进程、文件 ACL、ucode 插件加载、`iwinfo` 提供者 |
| `ucode`、`ucode-mod-fs`、`ucode-mod-uci`、`ucode-mod-ubus` | ucode 运行时及 fs / uci / ubus 模块 |
| `cgi-io` | 固件上传（`/cgi-bin/cgi-upload`） |
| `logd` | 系统日志来源 |

## 编译安装（接入 OpenWrt 构建树）

```sh
# 方式一 —— 直接复制本包
cp -a ap-ui <openwrt>/package/

# 方式二 —— 作为本地 feed
echo "src-link apui <仓库绝对路径>" >> feeds.conf
./scripts/feeds update apui && ./scripts/feeds install ap-ui
```

随后：

```sh
make menuconfig                     # Network → ap-ui
make package/ap-ui/compile          # 只出 ipk
make                                # 出整机固件（会带上本包）
```

本包与架构无关（`PKGARCH:=all`），仅包含脚本与静态页面。

### 开发期部署（免编译）

把载荷拷到运行中的设备并做软链：

```sh
put src/**  → /tmp/apui/
ln -sfn /tmp/apui /www/apui
/etc/init.d/rpcd restart
# 访问 http://<AP-IP>:8000/apui/index.html
```

## ubus 接口一览

所有 ucode 插件对象位于 `/usr/share/rpcd/ucode/`，由 rpcd 加载。

| 对象 | 方法 | 权限 | 说明 |
| --- | --- | --- | --- |
| `mk.apinfo` | `overview` | 读 | 一次性返回：系统、网络、流量计数、射频、终端 |
| `mk.apnet` | `settings` | 读 | `br-lan` 当前协议 + 运行时/uci 地址 + 回滚状态 |
| `mk.apnet` | `settings_set` | 写 | 应用 DHCP/静态配置；同网段校验；启动 60 秒自动回滚 |
| `mk.apnet` | `rollback_cancel` | 写 | 保留新设置，取消待执行的回滚 |
| `mk.apwireless` | `info` | 读 | 来自 `uci wireless` + `network.wireless` 的射频与接口 |
| `mk.apcloud` | `info` | 读 | 云平台对接配置（域名 / IP / 端口 / 协议）+ 服务运行状态 |
| `mk.apcloud` | `save` | 写 | 保存并重启 `xfrpc_loader`；联动 Portal / 健康检测云地址 |
| `mk.apportal` | `info` | 读 | `webauthd` 配置四段 + 运行状态（只读） |
| `mk.apportal` | `enabled` | 读 | 轻量查询：`webauthd` 是否已启用（供侧栏决定显示入口） |
| `mk.apportal` | `params` | 读 | `/etc/config/webauthd` 全部分段与选项（密钥脱敏） |
| `mk.apupgrade` | `info` | 读 | 设备 / 固件 / 存储 / 镜像 / 能力信息 |
| `mk.apupgrade` | `verify` | 写 | 对上传镜像执行 `sysupgrade -T`（不刷写） |
| `mk.apupgrade` | `flash` | 写 | 刷写并重启 —— 需要 `confirm="FLASH"` |
| `mk.apupgrade` | `discard` | 写 | 删除 `/tmp/firmware.bin` |
| `mk.apmaint` | `reboot_system` | 写 | 重启设备 —— 需要 `confirm="REBOOT"` |
| `mk.aplogs` | `logs` | 读 | `logd` 日志，支持 分页 / 级别 / 关键字 过滤 |
| `mk.aplogs` | `clear` | 写 | 重置 `logd` 缓冲 —— 需要 `confirm="CLEAR"` |
| `mk.procs` | `list` | 读 | 读取 `/proc` 返回全部运行进程（PID/PPID/用户/状态/内存/命令行） |

浏览器还会**直接**调用两个原生对象（不经 `mk.*`），以规避 rpcd 托管插件内嵌套 `ubus` 调用导致的死锁：

- `iwinfo` —— `info`、`assoclist`、`scan`
- `webauthd.session` —— `list_users`、`control_status`、`drop_user`

访问控制定义在 [apui.json](src/usr/share/rpcd/acl.d/apui.json)（最小权限），并配套标准的 [`superuser`](src/usr/share/rpcd/acl.d/superuser.json) 角色。

## 安全设计

- **基于会话的鉴权**：所有 RPC 携带 rpcd 会话 id；调用被拒（`-32002`）时清除本地会话并跳转登录页。
- **网络改动带回滚兜底**：`settings_set` 拒绝写入与当前网段不同的新 IP，备份 `/etc/config/network`，并启动 60 秒回滚定时器，用户以「保留修改」取消。回滚以分离的 `system()` 进程运行，断线不会将其杀死。
- **破坏性操作需显式确认**：刷固件需 `FLASH`，重启需 `REBOOT`，清日志需 `CLEAR`。
- **密钥永不回显**：Wi-Fi 密钥、RADIUS 密钥、Portal 密钥类选项仅回传「是否已设置」，`xfrpc_loader` 的 auth 段与 `/tmp/xfrpc_loader.json` 不下发前端。
- **云平台配置隔离**：`mk.apcloud` 只读写 `xfrpc_loader` 的 `main` 段，不触碰 `auth` 段（含设备密码）。

## 兼容性

在基于 OpenWrt 的 AP 固件（Monkfish AX835，固件 v0.0.6，内核 6.12.74）上开发与实测。任何具备 `rpcd-mod-ucode` 与 `ucode-mod-ubus` 的较新 OpenWrt 均可运行。

## 许可证

本项目采用 **Apache License 2.0** 许可。完整条款见 [LICENSE](LICENSE)。

```
Copyright 2026 Monkfish IoT

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0
```
