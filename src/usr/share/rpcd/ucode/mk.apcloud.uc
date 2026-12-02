#!/usr/bin/env ucode
// SPDX-FileCopyrightText: 2026 Monkfish IoT
// SPDX-License-Identifier: Apache-2.0

'use strict';

/* AP 管理界面 · mk.apcloud
 * ubus 对象：mk.apcloud
 *   读：info            写：save
 *
 * 职责：「云平台」页 —— 设备侧 xfrpc_loader 的云平台对接配置
 *   （/etc/config/xfrpc_loader 的 main 段：域名 / IP / 端口 / 协议）。
 *   保存后重启 xfrpc_loader 服务，由其 procd 脚本重新生成
 *   /tmp/xfrpc_loader.json 并拉起守护进程。
 *
 * 安全底线：
 *   - 只读写 main 段的 server_name / server_ip / server_port / protocol / local_if；
 *     不碰 auth 段与 /tmp/xfrpc_loader.json（内含 auth.default_password，禁止下发前端）。
 *   - server_name 与 server_ip 至少配置一项（与 xfrpc_loader 二进制校验一致）。
 *   - 协议仅接受 http / https（与 protocol_parse 支持范围一致）。
 */

import { popen } from 'fs';

let uci = require('uci');

/* ================= 工具 ================= */

function trim(s) {
	if (type(s) !== 'string') return '';
	return replace(s, /^[ \t\r\n]+|[ \t\r\n]+$/g, '');
}

/* 执行命令并取回 stdout（fs.popen，与 mk.apinfo.uc 的 shOut 一致） */
function shOut(cmd) {
	let fh = null;
	try { fh = popen(cmd); } catch (e) { return ''; }
	if (fh === null)
		return '';
	let out = '';
	try {
		let chunk = fh.read(4096);
		while (chunk !== null && chunk !== '') {
			out += chunk;
			chunk = fh.read(4096);
		}
	} catch (e) {}
	try { fh.close(); } catch (e) {}
	return out;
}

/* ps -wwww 里按命令行特征找进程（与 mk.apinfo.uc 保持一致的特征）。
 * loader 是 /usr/bin/xfrpc_loader，xfrpc 是 "xfrpc -f -c ..."；
 * popen 自身的 "sh -c ps" 行不含这些词。 */
function findProc(needle) {
	let out = shOut('ps -wwww 2>/dev/null');
	let lines = split(out, '\n');
	for (let i = 0; i < length(lines); i++) {
		if (match(lines[i], needle) === null)
			continue;
		let f = split(trim(lines[i]), /[[:space:]]+/);
		if (length(f) < 1)
			continue;
		return { running: true, pid: f[0] };
	}
	return { running: false, pid: '' };
}

/* 开机自启：/etc/rc.d/ 下是否存在 S??xfrpc_loader 启动链接。
 * 注意：ucode 的 match() 第二参传「字符串」是全等比较（非子串查找），
 * 故 S 前缀用正则字面量，服务名用 index() 做子串查找。 */
function bootEnabled(name) {
	let out = shOut('ls /etc/rc.d/ 2>/dev/null');
	let lines = split(out, '\n');
	for (let i = 0; i < length(lines); i++) {
		let line = trim(lines[i]);
		if (match(line, /^S[0-9]/) === null)
			continue;
		if (index(line, name) === null)
			continue;
		return true;
	}
	return false;
}

function validIpv4(s) {
	if (type(s) !== 'string' || match(s, /^[0-9]{1,3}(\.[0-9]{1,3}){3}$/) === null)
		return false;
	let oct = split(s, '.');
	for (let i = 0; i < 4; i++) {
		let v = int(oct[i]);
		if (type(v) !== 'int' || v < 0 || v > 255) return false;
	}
	return true;
}

/* 域名格式：字母/数字/点/连字符组成，不以点或连字符开头结尾 */
function validDomain(s) {
	if (type(s) !== 'string' || s === '' || length(s) > 64)
		return false;
	return match(s, /^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$/) !== null;
}

/* ================= 读 ================= */

function info() {
	let cur = uci.cursor();
	if (!cur.load('xfrpc_loader'))
		return { error: '无法加载 xfrpc_loader 配置（配置文件缺失？）' };

	let all = cur.get_all('xfrpc_loader');
	let main = (type(all) === 'object' && type(all.main) === 'object') ? all.main : {};

	/* 服务器地址展示：域名优先级高于 IP（与 xfrpc_loader 行为一致） */
	let name = (type(main.server_name) === 'string') ? main.server_name : '';
	let ip = (type(main.server_ip) === 'string') ? main.server_ip : '';
	let display = name || ip;

	let loader = findProc(/xfrpc_loader/);
	let xfrpc = findProc(/xfrpc -f/);
	let boot = bootEnabled('xfrpc_loader');

	return {
		config: {
			server_name: name,
			server_ip: ip,
			server_port: (type(main.server_port) === 'string' && main.server_port !== '') ? main.server_port : '6999',
			protocol: (type(main.protocol) === 'string' && main.protocol !== '') ? main.protocol : 'https',
			local_if: (type(main.local_if) === 'string' && main.local_if !== '') ? main.local_if : 'br-lan'
		},
		status: {
			present: (boot === true || loader.running === true || xfrpc.running === true),
			boot_enabled: boot,
			loader_running: loader.running,
			loader_pid: loader.pid,
			xfrpc_running: xfrpc.running,
			xfrpc_pid: xfrpc.pid,
			server_display: display ? (main.protocol || 'https') + '://' + display + ':' + (main.server_port || '6999') : ''
		}
	};
}

/* ================= 写 ================= */

function save(args) {
	/* 1. 解析参数 */
	let name = (type(args.server_name) === 'string') ? trim(args.server_name) : '';
	let ip = (type(args.server_ip) === 'string') ? trim(args.server_ip) : '';
	let portStr = (type(args.server_port) === 'string') ? trim(args.server_port) : '';
	let port = (type(args.server_port) === 'int') ? args.server_port :
	           ((portStr !== '' && match(portStr, /^[0-9]+$/) !== null) ? int(portStr) : null);
	let protocol = (type(args.protocol) === 'string') ? trim(args.protocol) : '';

	/* 2. 校验（与 xfrpc_loader 二进制 config 校验口径一致） */
	if (name === '' && ip === '')
		die('域名与 IP 至少配置一项');
	if (name !== '' && !validDomain(name))
		die('域名格式不合法：' + name + '（仅允许字母、数字、点、连字符，长度 1-64）');
	if (ip !== '' && !validIpv4(ip))
		die('IP 地址格式不合法：' + ip);
	if (port === null || type(port) !== 'int' || port < 1 || port > 65535)
		die('端口需在 1 - 65535 之间');
	if (protocol !== 'http' && protocol !== 'https')
		die('协议仅支持 http 或 https（本次为：' + protocol + '）');
	/* 域名优先级高于 IP，二者相同值无意义时给出提示性拦截 */
	if (name !== '' && ip !== '' && name === ip)
		die('域名与 IP 配置了相同值，请只保留其中一项');

	/* 3. 写 uci（main 段缺失时补建命名段） */
	let cur = uci.cursor();
	if (!cur.load('xfrpc_loader'))
		die('无法加载 xfrpc_loader 配置');

	let all = cur.get_all('xfrpc_loader');
	if (type(all) !== 'object' || type(all.main) !== 'object') {
		cur.add('xfrpc_loader', 'main', 'main');
	}

	cur.set('xfrpc_loader', 'main', 'server_name', name);
	cur.set('xfrpc_loader', 'main', 'server_ip', ip);
	cur.set('xfrpc_loader', 'main', 'server_port', '' + port);
	cur.set('xfrpc_loader', 'main', 'protocol', protocol);

	if (cur.commit('xfrpc_loader') !== true)
		die('提交 xfrpc_loader 配置失败');

	/* 4. 重启服务生效（procd 脚本会重新生成 /tmp/xfrpc_loader.json 并拉起进程；
	 *    rpcd 的 system() 是 fork+exec，不阻塞会话；仅隧道重建，不影响设备可达性） */
	system('/etc/init.d/xfrpc_loader restart >/dev/null 2>&1');

	/* 5. 云地址联动（域名优先，无域名用 IP；PORTAL 端口 9091）：
	 *    webauthd(portal_type=3) 与 device_health 的 init 启动时会自动跟随
	 *    xfrpc_loader 同步各自配置；此处仅在云地址确实变化时后台重启对应
	 *    服务让同步立即生效——webauthd 重启约 35s 且清空已认证客户端
	 *    （需重新认证），无变化时不打扰。 */
	const cloudHost = name || ip || '';
	if (cloudHost) {
		const wantUrl = 'http://' + cloudHost + ':9091';
		const curProxy = cur.get('webauthd', 'portal', 'proxy_pass') || '';
		const curUrl   = cur.get('webauthd', 'portal', 'portal_url') || '';
		if (curProxy !== wantUrl || curUrl !== wantUrl)
			system('( /etc/init.d/webauthd restart >/dev/null 2>&1 ) &');
		const curDomain = cur.get('device_health', 'global', 'cloud_domain') || '';
		if (curDomain !== cloudHost)
			system('( /etc/init.d/device_health restart >/dev/null 2>&1 ) &');
	}

	return {
		applied: true,
		server: {
			server_name: name,
			server_ip: ip,
			server_port: '' + port,
			protocol: protocol
		},
		message: '云平台配置已保存，xfrpc_loader 正在重启；PORTAL/健康检测云地址已联动。'
	};
}

/* ================= 出口 ================= */

function guarded(fn) {
	try { return fn(); }
	catch (e) {
		return { error: (type(e) === 'object') ? e.message : ('' + e) };
	}
}

const methods = {
	info: {
		call: function() { return guarded(function() { return info(); }); }
	},
	save: {
		args: { server_name: '', server_ip: '', server_port: '', protocol: '' },
		call: function(r) { return guarded(function() { return save(r.args); }); }
	}
};

return { 'mk.apcloud': methods };
