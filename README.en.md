# AP-UI

[简体中文](README.md) / **English**

A lightweight, self-contained web management interface for OpenWrt-based access points. **No LuCI dependency whatsoever** — no Lua, no LuCI controllers, no `luci-base` UI. The browser talks directly to OpenWrt's native `ubus` / `rpcd` JSON-RPC bus, and a thin ucode middle layer (the `mk.ap*` ubus objects) performs all privileged operations.

> **Documentation site**: [http://monkfish.cn](http://monkfish.cn) ｜ [AP-UI page](http://monkfish.cn/apui/index.html)
>
> **Companion projects**: [`MonkFish-UI`](https://github.com/monkfish-iot/MonkFish-UI) (cloud management console), [`xfrpc_loader`](https://github.com/monkfish-iot/xfrpc_loader) (device-side tunnel daemon), [`webauthd`](https://github.com/monkfish-iot/webauthd) (Portal auth daemon)

| Item | Details |
|------|---------|
| Backend | ucode plugins (rpcd-hosted ubus objects) |
| Frontend | Plain static HTML/CSS/JS, served by `uhttpd` |
| License | Apache-2.0 |
| Architecture | Architecture-independent (`PKGARCH:=all`) — scripts and static pages only |
| Dependencies | `rpcd`, `ucode`, `uhttpd`, `cgi-io`, `logd` (pulled in automatically) |
| **No** dependencies | `luci-*`, `nftables`, `iw`, `dnsmasq` |

## Architecture

```text
Browser ──POST /ubus──▶ uhttpd ──▶ rpcd (JSON-RPC) ──▶ ucode plugin (mk.ap*)
                                                          │
                                                          ├─▶ uci    (config read/write)
                                                          ├─▶ ubus   (system / network / log)
                                                          └─▶ files  (/proc, /sys, /tmp)
```

Target overlay size is ~900 KB — the entire frontend is static HTML plus a handful of CSS/JS assets, and the backend is a few kilobytes of ucode scripts.

## Screenshots

| Dashboard | Wireless | Firmware |
| :---: | :---: | :---: |
| ![Dashboard](snapshots/index.png) | ![Wireless](snapshots/wifi.png) | ![Firmware](snapshots/firmware.png) |

| Online Users | WebAuthd Params |
| :---: | :---: |
| ![Online Users](snapshots/online_users.png) | ![WebAuthd Params](snapshots/running_config.png) |

## Features

- **Dashboard** — system / board / firmware KPIs, memory usage, uptime; a real-time uplink traffic chart (front-end differential sampling of `/proc/net/dev`, uplink auto-detected via the default gateway's bridge FDB entry); per-radio status cards; live client list (`iwinfo assoclist`).
- **Network settings** — switch `br-lan` between DHCP client and static IPv4, with IP / prefix / gateway / DNS editing and validation; **60-second auto-rollback safety net** so a remote misconfiguration can never brick the device.
- **Wireless info** — read-only radio & interface parameters from `uci wireless` + `network.wireless status`, live channel / TX power / noise / link quality via `iwinfo`, and on-demand channel scanning.
- **Cloud platform config** — device-side `xfrpc_loader` peer settings (domain / IP / port / protocol); saves trigger an `xfrpc_loader` restart plus automatic Portal / health-check cloud-URL sync. The `auth` segment is **never exposed**; only `main` is touched.
- **Portal auth info (read-only)** — `webauthd` config (base / portal / radius / white_list sections) and runtime state (process, ubus object, nginx proxy, listening ports). Secret fields are reported as "set / not set" only.
- **Portal online users** — direct `webauthd.session list_users` calls with pagination and per-session forced logoff.
- **WebAuthd runtime params** — read-only dump of `/etc/config/webauthd` (all sections and options, secrets masked).
- **Firmware upgrade** — drag-and-drop sysupgrade image upload (via `cgi-io` to `/tmp/firmware.bin`), image verification (`sysupgrade -T`), md5/sha256, and an explicit `FLASH`-confirmation flash step.
- **System log** — `logd` ring buffer viewer with All / System / Auth tabs, level filter, keyword search, auto-refresh, and a `CLEAR`-confirmation reset.
- **Login / session** — reuses rpcd's built-in `session` object; session id kept in `localStorage`, expired sessions auto-redirect to the login page.

## Project structure

```text
ap-ui/
├── Makefile                                  OpenWrt package recipe (self-contained)
├── LICENSE                                   Apache-2.0
├── files/etc/uci-defaults/95-ap-ui           first-boot script (site root redirect + rpcd restart)
├── snapshots/                                screenshots for this README
└── src/                                      the single payload source of truth
    ├── www/                                  → /www/apui/        (static frontend)
    │   ├── login.html  index.html  network.html
    │   ├── wireless.html  upgrade.html  logs.html
    │   ├── cloud.html  portal-users.html  webauthd-params.html
    │   └── assets/{css,js,layout,webfonts}
    └── usr/share/rpcd/
        ├── ucode/*.uc                        → /usr/share/rpcd/ucode/   (mk.ap* ubus objects)
        └── acl.d/*.json                      → /usr/share/rpcd/acl.d/  (role definitions)
```

## Required packages

Installed automatically as package dependencies:

| Package | Purpose |
| --- | --- |
| `uhttpd`, `uhttpd-mod-ubus` | HTTP server + `/ubus` JSON-RPC endpoint |
| `rpcd`, `rpcd-mod-file`, `rpcd-mod-ucode`, `rpcd-mod-iwinfo` | RPC daemon, file ACL, ucode plugin loader, `iwinfo` provider |
| `ucode`, `ucode-mod-fs`, `ucode-mod-uci`, `ucode-mod-ubus` | ucode runtime + fs / uci / ubus modules |
| `cgi-io` | firmware upload (`/cgi-bin/cgi-upload`) |
| `logd` | system log source |

## Installation into an OpenWrt build tree

```sh
# Option 1 — copy the package directly
cp -a ap-ui <openwrt>/package/

# Option 2 — add as a local feed
echo "src-link apui <absolute-repo-path>" >> feeds.conf
./scripts/feeds update apui && ./scripts/feeds install ap-ui
```

Then:

```sh
make menuconfig                     # Network → ap-ui
make package/ap-ui/compile          # build the .ipk only
make                                # build the full firmware (includes this package)
```

The package is architecture-independent (`PKGARCH:=all`) — it ships only scripts and static pages.

### Development deployment (no build required)

Copy the payload onto a running device and symlink it:

```sh
put src/**  → /tmp/apui/
ln -sfn /tmp/apui /www/apui
/etc/init.d/rpcd restart
# open http://<AP-IP>:8000/apui/index.html
```

## ubus API reference

All plugin objects live in `/usr/share/rpcd/ucode/` and are loaded by rpcd.

| Object | Method | Access | Description |
| --- | --- | --- | --- |
| `mk.apinfo` | `overview` | read | one-shot snapshot: system, network, traffic counters, radios, clients |
| `mk.apnet` | `settings` | read | current `br-lan` proto + runtime/uci addresses + rollback state |
| `mk.apnet` | `settings_set` | write | apply DHCP/static config; validates same-subnet; starts 60 s auto-rollback |
| `mk.apnet` | `rollback_cancel` | write | keep the new settings, cancel the pending rollback |
| `mk.apwireless` | `info` | read | radios & interfaces from `uci wireless` + `network.wireless` |
| `mk.apcloud` | `info` | read | cloud peer config (domain / IP / port / protocol) + service runtime state |
| `mk.apcloud` | `save` | write | save and restart `xfrpc_loader`; auto-sync Portal / health-check cloud URLs |
| `mk.apportal` | `info` | read | full `webauthd` config (4 sections) + runtime state (read-only) |
| `mk.apportal` | `enabled` | read | lightweight query: is `webauthd` enabled? (sidebar entry gating) |
| `mk.apportal` | `params` | read | all `/etc/config/webauthd` sections and options (secrets masked) |
| `mk.apupgrade` | `info` | read | device / firmware / storage / image / capability info |
| `mk.apupgrade` | `verify` | write | `sysupgrade -T` the uploaded image (no flash) |
| `mk.apupgrade` | `flash` | write | flash the image and reboot — requires `confirm="FLASH"` |
| `mk.apupgrade` | `discard` | write | delete `/tmp/firmware.bin` |
| `mk.apmaint` | `reboot_system` | write | reboot the device — requires `confirm="REBOOT"` |
| `mk.aplogs` | `logs` | read | `logd` entries with tab / level / keyword filtering |
| `mk.aplogs` | `clear` | write | reset the `logd` buffer — requires `confirm="CLEAR"` |
| `mk.procs` | `list` | read | read `/proc` and return all running processes (PID/PPID/user/state/memory/command line) |

The browser also calls two native objects **directly** (never through `mk.*`) to avoid a known ucode nested-`ubus` deadlock inside rpcd-hosted plugins:

- `iwinfo` — `info`, `assoclist`, `scan`
- `webauthd.session` — `list_users`, `control_status`, `drop_user`

Access control is defined in [apui.json](src/usr/share/rpcd/acl.d/apui.json) (least privilege) alongside the standard [`superuser`](src/usr/share/rpcd/acl.d/superuser.json) role.

## Security notes

- **Session-based auth**: every RPC is made with an rpcd session id; a rejected call (`-32002`) clears the local session and redirects to login.
- **Failsafe network changes**: `settings_set` refuses a new IP outside the current subnet, backs up `/etc/config/network`, and arms a 60-second rollback timer that the user cancels with "Keep changes". The rollback runs as a detached `system()` process, so a dropped connection never kills it.
- **Explicit destructive confirmations**: firmware flash requires `FLASH`, reboot requires `REBOOT`, log clear requires `CLEAR`.
- **Secrets are never echoed**: Wi-Fi keys, RADIUS secrets and Portal password fields are reported as "set / not set" only. `mk.apcloud` never reads `xfrpc_loader`'s `auth` segment (which contains device credentials) and never touches `/tmp/xfrpc_loader.json`.
- **Cloud config isolation**: `mk.apcloud` only touches the `main` section of `/etc/config/xfrpc_loader`.

## Compatibility

Developed and tested on a Monkfish AX835 AP firmware (v0.0.6, kernel 6.12.74). Should work on any reasonably recent OpenWrt with `rpcd-mod-ucode` and `ucode-mod-ubus`.

## License

Licensed under the **Apache License, Version 2.0**. The full text is in [LICENSE](LICENSE).

```
Copyright 2026 Monkfish IoT

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0
```
