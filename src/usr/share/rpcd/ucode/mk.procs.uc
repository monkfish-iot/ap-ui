#!/usr/bin/env ucode
// SPDX-FileCopyrightText: 2026 Monkfish IoT
// SPDX-License-Identifier: Apache-2.0

'use strict';

/* AP-UI · mk.procs
 * ubus 对象：mk.procs
 * 方法：list —— 读取 /proc 返回全部运行进程（含 PID/PPID/用户/状态/内存/命令行）
 *
 * 返回形状：
 * {
 *   total: 128, truncated: false, max: 500,
 *   processes: [
 *     { pid: 1, ppid: 0, user: "root", state: "S",
 *       vsz_kb: 1332, rss_kb: 840, cmd: "/sbin/procd" }
 *   ]
 * }
 *
 * 说明：仅读取 /proc，不执行外部命令；进程在读取过程中退出时直接跳过。
 */

import { readfile, lsdir } from 'fs';

const MAX_PROCESSES = 500;
const MAX_CMD_LEN = 200;

function readOr(path) {
	try {
		return readfile(path) || '';
	} catch (e) {
		return '';
	}
}

/* /etc/passwd → uid 到用户名的映射 */
function loadUsers() {
	let map = {};
	let lines = split(readOr('/etc/passwd'), '\n');
	for (let i = 0; i < length(lines); i++) {
		let p = split(lines[i], ':');
		if (length(p) >= 3)
			map[p[2]] = p[0];
	}
	return map;
}

/* /proc/<pid>/status 的 Uid 行 → 用户名 */
function readUser(pid, users) {
	let lines = split(readOr('/proc/' + pid + '/status'), '\n');
	for (let i = 0; i < length(lines); i++) {
		if (index(lines[i], 'Uid:') !== 0)
			continue;
		let p = split(trim(substr(lines[i], 4)), /[[:space:]]+/);
		if (length(p) > 0)
			return users[p[0]] || p[0];
	}
	return '';
}

/* /proc/<pid>/cmdline（NUL 分隔）→ 单行命令；内核线程无 cmdline 时回退 [comm] */
function readCmd(pid, comm) {
	let parts = split(readOr('/proc/' + pid + '/cmdline'), '\0');
	let args = [];
	for (let i = 0; i < length(parts); i++) {
		if (parts[i] !== '')
			push(args, parts[i]);
	}
	let cmd = join(' ', args);
	if (cmd === '')
		cmd = '[' + comm + ']';
	if (length(cmd) > MAX_CMD_LEN)
		cmd = substr(cmd, 0, MAX_CMD_LEN) + '...';
	return cmd;
}

/* 解析 /proc/<pid>/stat：comm 可能含空格/括号，按最后一个 ')' 截断 */
function parseStat(pid) {
	let raw = readOr('/proc/' + pid + '/stat');
	if (raw === '')
		return null;
	let lp = index(raw, '(');
	let rp = rindex(raw, ')');
	if (lp < 0 || rp <= lp)
		return null;
	let comm = substr(raw, lp + 1, rp - lp - 1);
	let f = split(trim(substr(raw, rp + 1)), /[[:space:]]+/);
	if (length(f) < 22)
		return null;
	return {
		comm: comm,
		state: f[0],
		ppid: int(f[1]) || 0,
		vsz_kb: int((int(f[20]) || 0) / 1024),
		rss_kb: int((int(f[21]) || 0) * 4)   /* rss 单位为页，按 4 KiB 页换算 */
	};
}

function listProcesses() {
	let users = loadUsers();
	let entries = lsdir('/proc') || [];
	let list = [];

	for (let i = 0; i < length(entries); i++) {
		let name = entries[i];
		if (match(name, /^[0-9]+$/) === null)
			continue;
		let st = parseStat(name);
		if (st === null)
			continue;
		push(list, {
			pid: int(name),
			ppid: st.ppid,
			user: readUser(name, users),
			state: st.state,
			vsz_kb: st.vsz_kb,
			rss_kb: st.rss_kb,
			cmd: readCmd(name, st.comm)
		});
	}

	list = sort(list, function(a, b) { return a.pid - b.pid; });
	let total = length(list);
	let truncated = false;
	if (total > MAX_PROCESSES) {
		list = slice(list, 0, MAX_PROCESSES);
		truncated = true;
	}
	return { total: total, truncated: truncated, max: MAX_PROCESSES, processes: list };
}

const methods = {
	list: {
		call: function(request) {
			try {
				return listProcesses();
			} catch (e) {
				system('logger -t mk.procs "list error"');
				return { error: '' + e };
			}
		}
	}
};

return { 'mk.procs': methods };
