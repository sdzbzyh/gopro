/* Supertube Web 桌面逻辑 — 无依赖 vanilla JS */
'use strict';
const $ = s => document.querySelector(s);
const $$ = s => [...document.querySelectorAll(s)];

/* ---------- 时钟 ---------- */
function tickClock() {
  const d = new Date(), p = n => String(n).padStart(2, '0');
  $('#clock').textContent = `${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`;
}
setInterval(tickClock, 1000); tickClock();

/* ---------- 窗口管理 ---------- */
let z = 20;
function openWin(id) {
  const w = document.getElementById(id);
  if (!w) return;
  w.hidden = false; w.style.zIndex = ++z;
  const ifr = w.querySelector('iframe[data-src]');
  if (ifr && !ifr.src.endsWith('about:blank') && !ifr.dataset.loaded) {
    const base = ifr.dataset.port
      ? `${location.protocol}//${location.hostname}:${ifr.dataset.port}${ifr.dataset.src}`
      : ifr.dataset.src;
    ifr.src = base; ifr.dataset.loaded = '1';
  }
  if (!w.dataset.placed) {                       // 首次打开轻微错位, 避免完全重叠; 文件窗走 CSS 近全屏定位不套用 (会溢出右下)
    if (id !== 'w-files' && id !== 'w-dl') {
      w.style.left = (130 + (z % 5) * 26) + 'px';
      w.style.top = (70 + (z % 5) * 22) + 'px';
    }
    w.dataset.placed = '1';
  }
  if (id === 'w-wifi') wfStart();
  if (id === 'w-tc') tcStart();
  if (id === 'w-log') logStart();
}
$$('.ico').forEach(b => b.addEventListener('click', () => {
  if (b.dataset.win === 'w-files') openFilesAt('/');
  else openWin(b.dataset.win);
}));
$$('.win .x').forEach(b => b.addEventListener('click', () => {
  const w = b.closest('.win'); w.hidden = true;
  if (w.id === 'w-wifi') wfStop();
  if (w.id === 'w-tc') tcStop();
  if (w.id === 'w-log') logStop();
}));

/* 拖拽 (pointer events, 兼容鼠标+触屏) */
$$('.wbar').forEach(bar => {
  bar.addEventListener('pointerdown', e => {
    if (e.target.classList.contains('x')) return;
    const w = bar.closest('.win'), r = w.getBoundingClientRect();
    const dx = e.clientX - r.left, dy = e.clientY - r.top;
    w.style.left = r.left + 'px'; w.style.top = Math.max(44, r.top) + 'px';
    w.style.right = 'auto'; w.style.margin = '0';
    const mv = ev => {
      w.style.left = Math.min(Math.max(0, ev.clientX - dx), innerWidth - 80) + 'px';
      w.style.top = Math.min(Math.max(44, ev.clientY - dy), innerHeight - 48) + 'px';
    };
    const up = () => { removeEventListener('pointermove', mv); };
    addEventListener('pointermove', mv);
    addEventListener('pointerup', up, { once: true });
    e.preventDefault();
  });
});

/* ---------- toast ---------- */
let toastT;
function toast(msg, ms = 2600) {
  const t = $('#toast'); t.textContent = msg; t.hidden = false;
  clearTimeout(toastT); toastT = setTimeout(() => { t.hidden = true; }, ms);
}

/* ---------- API ---------- */
async function api(op) {
  try {
    const r = await fetch('api/action.sh?op=' + encodeURIComponent(op),
      { headers: { 'X-Desk': '1' } });
    return (await r.text()).trim();
  } catch (e) { return 'error: ' + e; }
}
/* 通用 CGI 调用: ep=脚本名, obj=查询参数; csrf=带 X-Desk 头 (写操作) */
async function callApi(ep, obj = {}, csrf = true) {
  try {
    const q = new URLSearchParams(obj).toString();
    const r = await fetch('api/' + ep + (q ? '?' + q : ''),
      csrf ? { headers: { 'X-Desk': '1' } } : {});
    return (await r.text()).trim();
  } catch (e) { return 'error: ' + e; }
}
async function getStatus() {
  try {
    const r = await fetch('api/status.sh', { cache: 'no-store' });
    return await r.json();
  } catch (e) { return null; }
}

/* ---------- 状态轮询 ---------- */
function fmtUp(sec) {
  const d = Math.floor(sec / 86400), h = Math.floor(sec % 86400 / 3600),
        m = Math.floor(sec % 3600 / 60);
  return (d ? d + ' 天 ' : '') + h + ' 小时 ' + m + ' 分';
}
function fmtMB(kb) { return kb >= 1048576 ? (kb / 1048576).toFixed(1) + ' GB' : Math.round(kb / 1024) + ' MB'; }

let upState = 'idle';
let lastStatus = null;
async function poll() {
  const s = await getStatus();
  if (!s) { $('#svchip').textContent = '⚠️ API 离线'; return; }
  lastStatus = s;
  const host = location.hostname;
  $('#ipchip').textContent = s.ip || host;
  const on = Object.values(s.svc || {}).filter(Boolean).length;
  $('#svchip').textContent = `● ${on} 服务在线`;

  const memPct = s.mem_total ? Math.round(100 * s.mem_used / s.mem_total) : 0;
  $('#memb').style.width = memPct + '%';
  $('#memb').classList.toggle('hot', memPct > 85);
  $('#memt').textContent = `${fmtMB(s.mem_used)} / ${fmtMB(s.mem_total)} (${memPct}%)`;
  $('#upt').textContent = fmtUp(s.uptime_s);
  $('#loadt').textContent = '负载 ' + s.load + (s.parked_drv > 0 ? '（含驱动停泊×' + s.parked_drv + '）' : '');
  const dPct = s.disk_total ? Math.round(100 * s.disk_used / s.disk_total) : 0;
  $('#diskb').style.width = dPct + '%';
  $('#diskb').classList.toggle('hot', dPct > 90);
  { const _sh = $('#sysdisk-head'), _sd = s.disk_dev || '';
    if (_sh && _sd) {
      $('#sysdisk-head').textContent = (s.disk_model || '系统盘') + ' · ' + _sd.replace(/([0-9]+|p[0-9]+)$/, '');
      $('#sysdisk-name').textContent = '▸ ' + (s.disk_label ? s.disk_label + ' (' + _sd + ')' : _sd + ' (/)');
      $('#sysdisk-meta').textContent = (s.disk_fst || '?') + ' · ' + fmtMB(s.disk_total) + ' · 已用 ' + dPct + '%';
    } }

  $('#s-host').textContent = s.hostname;
  $('#s-ip').textContent = s.ip || '–';
  $('#s-ver').textContent = s.version;
  $('#s-up').textContent = fmtUp(s.uptime_s);
  $('#s-mem').textContent = `${fmtMB(s.mem_used)} / ${fmtMB(s.mem_total)}`;
  $('#s-swap').textContent = s.swap_total ? `${fmtMB(s.swap_used)} / ${fmtMB(s.swap_total)}` : '–';
  $('#s-disk').textContent = `${fmtMB(s.disk_used)} / ${fmtMB(s.disk_total)}${s.disk_dev ? ' (' + s.disk_dev + (s.disk_model ? ' · ' + s.disk_model : '') + ')' : ''}`;
  $('#s-load').textContent = s.load + (s.parked_drv > 0 ? '（含驱动停泊×' + s.parked_drv + '）' : '');
  const names = { smb: 'Samba', minidlna: 'DLNA', aria2: 'aria2', sshd: 'SSH', lighttpd: 'Web', filebrowser: '文件' };
  $('#s-svc').textContent = Object.entries(s.svc || {})
    .map(([k, v]) => `${names[k] || k}${v ? '✓' : '✗'}`).join('  ');
  $('#svc-smb').textContent = s.svc.smb ? ' ✓' : ' ✗';
  $('#svc-dlna').textContent = s.svc.minidlna ? ' ✓' : ' ✗';
  $('#svc-aria2').textContent = s.svc.aria2 ? ' ✓' : ' ✗';
  $('#media-svc').textContent = '服务状态：minidlna ' + (s.svc.minidlna ? '运行中 ✓' : '未运行 ✗');
  $('#a-ver').textContent = s.version;
  $('#smb-addr').textContent = `\\\\${host}\\root`;
  $('#smb-mount').textContent = `mount -t cifs //${host}/root /mnt -o user=root,pass=gopro`;

  /* 设置表单回填 (仅在用户未触碰且字段为空时) */
  const tzSel = $('#set-tz');
  if (s.tz && tzSel.value === '' && tzSel.dataset.touched !== '1' &&
      [...tzSel.options].some(o => o.value === s.tz)) tzSel.value = s.tz;
  const ntpIn = $('#set-ntp');
  if (s.ntp_servers && ntpIn.value === '' && ntpIn.dataset.touched !== '1') ntpIn.value = s.ntp_servers;

  /* 升级状态联动 */
  if (s.up_state !== upState) {
    upState = s.up_state;
    if (upState === 'running') { $('#uplog').hidden = false; toast('系统升级进行中…'); }
    if (upState === 'done') {
      $('#uplog').hidden = false; toast('升级完成，系统已重启', 8000);
      callApi('sys.sh', { op: 'upclear' });   // /var/tmp 持久化, 不确认则每次开页都弹
    }
    if (upState === 'idle') $('#uplog').hidden = true;
    if (upState === 'failed') { $('#uplog').hidden = false; toast('⚠ 升级失败，详见日志'); enableBtns(); }
  }
  if (upState === 'running' || upState === 'done') {
    const log = s.up_log || '';
    $('#uplog').textContent = log.replace(/\|/g, '\n') || '（暂无输出）';
    $('#uplog').scrollTop = 9e5;
  }
}
setInterval(poll, 4000); poll();

/* ---------- 可移动存储 (右侧栏, 存储下方; 插入后出现) ---------- */
let storageCache = '';
function escHtml(s) {
  return String(s == null ? '' : s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
/* 桌面代理自动登录: 先向 fblogin.sh 取令牌预置 localStorage (同源 :80),
   再打开 /fb/files<path>; 取不到令牌则照常打开 (登录页退回)。 */
let fbTokP = null;
function fbToken() {
  if (!fbTokP) fbTokP = (async () => {
    try {
      const r = await callApi('fblogin.sh', {}, true);
      const m = r.match(/"token"\s*:\s*"([^"]+)"/);
      return m ? m[1] : null;
    } catch (e) { return null; }
  })();
  return fbTokP;
}
async function openFilesAt(path) {
  if (!path) path = '/';
  const tok = await fbToken();
  if (tok) { try { localStorage.setItem('auth', tok); } catch (e) {} }
  openWin('w-files');
  const ifr = document.querySelector('#w-files iframe');
  const url = '/fb/files' + path.split('/').map(encodeURIComponent).join('/');
  const abs = new URL(url, location.href).href;
  if (ifr.src !== abs) ifr.src = abs;
}
function renderStorage(d) {
  const box = $('#removable-box'), list = $('#removable-list');
  if (!box || !list) return;
  const disks = (d && d.disks) || [];
  if (!disks.length) { box.hidden = true; list.innerHTML = ''; return; }
  box.hidden = false;
  list.innerHTML = disks.map(disk => {
    const parts = (disk.parts || []).map(part => {
      const name = part.label ? part.label + ' (' + part.dev + ')' : part.dev;
      const meta = part.mounted
        ? (part.fstype || '?') + ' · ' + fmtMB(part.total_kb) + ' · 已用 ' + part.use_pct + '%'
        : (part.fstype || '未识别') + ' · ' + fmtMB(part.size_kb) + ' · 未挂载';
      const bar = (part.mounted && part.total_kb)
        ? '<span class="bar"><i style="width:' + part.use_pct + '%"></i></span>' : '';
      return '<button class="remob-part" data-dev="' + escHtml(part.dev) + '" data-mounted="' + part.mounted +
        '" data-mount="' + escHtml(part.mount || '') + '"><span class="remob-name">▸ ' + escHtml(name) +
        '</span><span class="sub">' + escHtml(meta) + '</span>' + bar + '</button>';
    }).join('');
    return '<div class="remob-disk"><div class="remob-head"><span>' + escHtml(disk.model || disk.dev) +
      ' · ' + escHtml(disk.dev) + '</span><button class="remob-eject" data-dev="' + escHtml(disk.dev) +
      '">⏏ 弹出</button></div>' + parts + '</div>';
  }).join('');
}
async function storagePoll() {
  let d;
  try {
    const r = await fetch('api/storage.sh?op=list', { cache: 'no-store' });
    d = await r.json();
  } catch (e) { return; }
  const key = JSON.stringify(d);
  if (key === storageCache) return;
  storageCache = key;
  renderStorage(d);
}
setInterval(storagePoll, 4000); storagePoll();

$('#removable-list').addEventListener('click', async e => {
  const ej = e.target.closest('.remob-eject');
  if (ej) {
    if (!confirm('安全弹出 ' + ej.dataset.dev + '? (将先卸载其全部已挂载分区)')) return;
    ej.disabled = true;
    toast(await callApi('storage.sh', { op: 'eject', dev: ej.dataset.dev }) || '弹出失败', 4000);
    storageCache = ''; setTimeout(storagePoll, 600);
    return;
  }
  const pt = e.target.closest('.remob-part');
  if (!pt) return;
  let mp = pt.dataset.mount;
  if (pt.dataset.mounted !== '1') {
    pt.disabled = true;
    const r = await callApi('storage.sh', { op: 'mount', dev: pt.dataset.dev });
    if (!r || r.indexOf('ok') !== 0) { toast(r || '挂载失败', 4000); pt.disabled = false; return; }
    mp = r.split(/\s+/)[1];
    storageCache = ''; setTimeout(storagePoll, 600);
  }
  openFilesAt(mp);
});

$('#sysdisk').addEventListener('click', e => openFilesAt(e.currentTarget.dataset.mount || '/'));

/* ---------- 操作按钮 ---------- */
function enableBtns() {
  ['#btn-power', '#btn-reboot', '#btn-upgrade'].forEach(s => $(s).disabled = false);
}
function freeze() { ['#btn-power', '#btn-reboot', '#btn-upgrade'].forEach(s => $(s).disabled = true); }

$('#btn-power').addEventListener('click', async () => {
  if (!confirm('确定关机？（服务将停止，之后可物理开机）')) return;
  freeze(); toast('正在关机…');
  const r = await api('poweroff'); toast('关机指令: ' + r, 6000);
});
$('#btn-reboot').addEventListener('click', async () => {
  if (!confirm('确定重启？')) return;
  freeze(); toast('正在重启…');
  const r = await api('reboot'); toast('重启指令: ' + r, 6000);
});
$('#btn-upgrade').addEventListener('click', async () => {
  if (upState === 'running') { $('#uplog').hidden = false; return; }
  if (!confirm('在线升级到最新系统？\n\n· 下载并校验 rootfs → 备份 /etc → 覆盖安装 → 自动重启\n· 升级期间请勿断电（约 2-5 分钟）')) return;
  freeze();
  const r = await api('upgrade');
  toast('升级已启动: ' + r, 4000);
  $('#uplog').hidden = false;
  upState = 'running';
  $('#uplog').textContent = '准备中…';
});

/* ============================================================
 * WiFi 窗口
 * ============================================================ */
const WF_LABEL = {
  disabled: '未启用', idle: '已启动 · 未连接', connecting: '连接中…',
  connected: '已连接 ✓', failed: '连接失败 ✗', nointerface: '无无线网卡', '': '–'
};
let wfTimer = null;
async function wfPoll() {
  const t = await callApi('wifi.sh', { op: 'status' }, false);
  let j = null;
  try { j = JSON.parse(t); } catch (e) { /* 非 JSON: 原样显示 */ }
  if (!j) { $('#wf-state').textContent = t || '–'; return; }
  $('#wf-state').textContent = WF_LABEL[j.state] || j.state;
  $('#wf-ssid').textContent = j.ssid || '–';
  $('#wf-ip').textContent = j.ip || '–';
  $('#wf-rssi').textContent = j.rssi ? j.rssi + ' dBm' : '–';
  if (j.last) {
    const m = { connecting: '⏳ 连接进行中…', connected: '✅ ' + j.last,
                failed: '❌ ' + j.last, disconnected: '已断开' };
    $('#wf-conn').textContent = m[j.last.split('|')[0]] || j.last;
  }
}
function wfStart() { wfPoll(); if (!wfTimer) wfTimer = setInterval(wfPoll, 3000); }
function wfStop() { clearInterval(wfTimer); wfTimer = null; }
$('#wf-refresh').addEventListener('click', wfPoll);
$('#wf-scan').addEventListener('click', async () => {
  $('#wf-progress').hidden = false; $('#wf-table').hidden = true;
  $('#wf-scan').disabled = true;
  const r = await callApi('wifi.sh', { op: 'scan' });
  $('#wf-scan').disabled = false; $('#wf-progress').hidden = true;
  if (!r || r.startsWith('scan-failed') || r.startsWith('403') || r.startsWith('no-')) {
    toast('扫描失败: ' + (r || '空响应')); return;
  }
  const lines = r.split('\n').filter(l => l.includes('|'));
  if (!lines.length) { toast('未发现网络'); return; }
  const tb = $('#wf-table tbody'); tb.textContent = '';
  for (const line of lines) {
    const [ssid, sig, freq, sec] = line.split('|');
    const tr = document.createElement('tr');
    const td = (v) => { const d = document.createElement('td'); d.textContent = v; return d; };
    tr.appendChild(td(ssid));
    tr.appendChild(td(sig ? sig + ' dBm' : '–'));
    tr.appendChild(td(freq ? (Number(freq) > 3000 ? freq + ' (5G)' : freq + ' (2.4G)') : '–'));
    tr.appendChild(td(sec === 'open' ? '开放' : sec === 'wep' ? 'WEP' : sec === 'wpa2' ? 'WPA2' : sec === 'wpa' ? 'WPA' : sec));
    const tda = document.createElement('td');
    const b = document.createElement('button');
    b.className = 'btn primary'; b.textContent = '选择';
    b.addEventListener('click', () => {
      $('#wf-man-ssid').value = ssid === '(隐藏)' ? '' : ssid;
      $('#wf-man-pass').value = ''; $('#wf-man-pass').focus();
      toast('已填入 SSID, 请输入密码');
    });
    tda.appendChild(b); tr.appendChild(tda);
    tb.appendChild(tr);
  }
  $('#wf-table').hidden = false;
});
$('#wf-connect').addEventListener('click', async () => {
  const ssid = $('#wf-man-ssid').value.trim();
  const pass = $('#wf-man-pass').value;
  if (!ssid) { toast('请填写 SSID'); return; }
  if (pass && pass.length < 8) { toast('密码至少 8 位 (或留空=开放网络)'); return; }
  if (pass && !confirm(`连接到 “${ssid}”？\n配置将持久化, 重启自动重连。`)) return;
  const r = await callApi('wifi.sh', { op: 'connect', ssid, pass });
  toast(r, 5000);
  $('#wf-conn').textContent = r;
  wfPoll();
});
$('#wf-disconnect').addEventListener('click', async () => {
  const r = await callApi('wifi.sh', { op: 'disconnect' });
  toast(r); wfPoll();
});

/* ============================================================
 * 系统管理: 服务开关 / 设置 / LED / 密码
 * ============================================================ */
$$('[data-svc]').forEach(b => b.addEventListener('click', async () => {
  const name = b.dataset.svc;
  const cur = lastStatus && lastStatus.svc
    ? { smb: lastStatus.svc.smb, dlna: lastStatus.svc.minidlna, aria2: lastStatus.svc.aria2 }[name]
    : 0;
  const act = cur ? 'stop' : 'start';
  b.disabled = true;
  const r = await callApi('sys.sh', { op: 'svc', name, act });
  b.disabled = false;
  toast(r, 4000);
  setTimeout(poll, 1200);
}));

$('#set-host').addEventListener('input', e => e.target.dataset.touched = '1');
$('#set-ntp').addEventListener('input', e => e.target.dataset.touched = '1');
$('#set-tz').addEventListener('change', e => e.target.dataset.touched = '1');

$('#btn-host').addEventListener('click', async () => {
  const v = $('#set-host').value.trim();
  if (!v) { toast('请输入主机名'); return; }
  toast(await callApi('sys.sh', { op: 'hostname', value: v }), 5000);
  setTimeout(poll, 800);
});
$('#btn-tz').addEventListener('click', async () => {
  const z = $('#set-tz').value;
  if (!z) { toast('请选择时区'); return; }
  toast(await callApi('sys.sh', { op: 'tz', zone: z }), 5000);
});
$('#btn-ntp').addEventListener('click', async () => {
  const v = $('#set-ntp').value.trim();
  if (!v) { toast('请输入 NTP 服务器'); return; }
  toast(await callApi('sys.sh', { op: 'ntp', servers: v }), 5000);
});
$('#btn-ntp-run').addEventListener('click', async () => {
  toast(await callApi('sys.sh', { op: 'ntp_run' }), 5000);
  toast('校时已启动, 完成后见 日志→校时', 4000);
});

$$('[data-ledstate]').forEach(b => b.addEventListener('click', async () => {
  toast(await callApi('sys.sh', { op: 'led', id: 'all', state: b.dataset.ledstate }), 4000);
}));
$('#btn-led-on').addEventListener('click', async () => {
  toast(await callApi('sys.sh', { op: 'led', id: $('#led-id').value, state: 'on' }), 4000);
});
$('#btn-led-off').addEventListener('click', async () => {
  toast(await callApi('sys.sh', { op: 'led', id: $('#led-id').value, state: 'off' }), 4000);
});

$('#btn-pw-root').addEventListener('click', async () => {
  const p = $('#pw-root').value;
  if (p.length < 8) { toast('root 密码至少 8 位'); return; }
  if (!confirm('确定修改 root SSH 密码？')) return;
  const r = await callApi('sys.sh', { op: 'passwd', target: 'root', pass: p });
  toast(r, 5000);
  if (!r.startsWith('fail')) $('#pw-root').value = '';
});
$('#btn-pw-fb').addEventListener('click', async () => {
  const p = $('#pw-fb').value;
  if (p.length < 12) { toast('filebrowser 密码至少 12 位'); return; }
  if (!confirm('确定修改 filebrowser admin 密码？（服务会短暂重启）')) return;
  const r = await callApi('sys.sh', { op: 'passwd', target: 'fb', pass: p });
  toast(r, 6000);
  if (!r.startsWith('fail')) $('#pw-fb').value = '';
});

/* ============================================================
 * 日志窗口
 * ============================================================ */
let logKind = 'dmesg', logTimer = null, logTouched = false;
async function logLoad() {
  const t = await callApi('log.sh', { op: logKind, n: 300 }, false);
  const v = $('#logview');
  v.textContent = t || '（空）';
  v.scrollTop = 9e5;
}
function logStart() { logLoad(); if (!logTimer && $('#log-auto').checked) logTimer = setInterval(logLoad, 4000); }
function logStop() { clearInterval(logTimer); logTimer = null; }
$$('#logtabs [data-log]').forEach(b => b.addEventListener('click', () => {
  $$('#logtabs .btn').forEach(x => x.classList.remove('primary'));
  b.classList.add('primary');
  logKind = b.dataset.log;
  logLoad();
}));
$('#log-refresh').addEventListener('click', logLoad);
$('#log-auto').addEventListener('change', e => {
  if (e.target.checked) { logTimer = setInterval(logLoad, 4000); }
  else { clearInterval(logTimer); logTimer = null; }
});

/* ---------- 转码 ---------- */
let tcTimer = null;
async function tcPoll() {
  const [lf, jf] = await Promise.all([
    callApi('transcode.sh', {op: 'list'}, false),
    callApi('transcode.sh', {op: 'jobs'}, false)]);
  let files = []; try { files = JSON.parse(lf).files || []; } catch (e) {}
  const fe = $('#tc-files');
  if (fe) {
    fe.textContent = '';
    if (!files.length) fe.innerHTML = '<p class="hint">收件箱为空 — 先用「文件管理」上传 MP4 到 /var/lib/transcode/inbox</p>';
    for (const f of files) {
      const row = document.createElement('div'); row.className = 'tc-row';
      const lb = document.createElement('span'); lb.textContent = f.name + ' (' + fmtMB(Math.round(f.size / 1024)) + ')';
      const b = document.createElement('button'); b.className = 'btn primary'; b.textContent = '转码';
      b.addEventListener('click', async () => { b.disabled = true; toast(await callApi('transcode.sh', {op: 'submit', file: f.name}) || '提交失败'); tcPoll(); });
      row.append(lb, b); fe.appendChild(row);
    }
  }
  let jobs = []; try { jobs = JSON.parse(jf).jobs || []; } catch (e) {}
  const je = $('#tc-jobs');
  if (je) {
    je.textContent = '';
    if (!jobs.length) je.innerHTML = '<p class="hint">暂无作业</p>';
    const LABEL = {queued: '排队', running: '转码中…', done: '完成', failed: '失败', cancelled: '已取消'};
    for (const j of jobs) {
      const row = document.createElement('div'); row.className = 'tc-row';
      const lb = document.createElement('span');
      lb.textContent = j.src + ' — ' + (LABEL[j.state] || j.state) + (j.state === 'done' && j.out ? ' → ' + j.out : '');
      row.appendChild(lb);
      if (j.state === 'queued') {
        const b = document.createElement('button'); b.className = 'btn'; b.textContent = '取消';
        b.addEventListener('click', async () => { toast(await callApi('transcode.sh', {op: 'cancel', id: j.id})); tcPoll(); });
        row.appendChild(b);
      }
      if (j.state === 'done' || j.state === 'failed' || j.state === 'cancelled') {
        const b = document.createElement('button'); b.className = 'btn'; b.textContent = '清除';
        b.addEventListener('click', async () => { toast(await callApi('transcode.sh', {op: 'clear', id: j.id})); tcPoll(); });
        row.appendChild(b);
      }
      je.appendChild(row);
    }
  }
}
function tcStart() { tcPoll(); if (!tcTimer) tcTimer = setInterval(tcPoll, 3000); }
function tcStop() { clearInterval(tcTimer); tcTimer = null; }
