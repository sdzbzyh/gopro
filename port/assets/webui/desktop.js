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
  if (!w.dataset.placed) {                       // 首次打开轻微错位, 避免完全重叠
    w.style.left = (130 + (z % 5) * 26) + 'px';
    w.style.top = (70 + (z % 5) * 22) + 'px';
    w.dataset.placed = '1';
  }
}
$$('.ico').forEach(b => b.addEventListener('click', () => openWin(b.dataset.win)));
$$('.win .x').forEach(b => b.addEventListener('click', () => { b.closest('.win').hidden = true; }));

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
async function poll() {
  const s = await getStatus();
  if (!s) { $('#svchip').textContent = '⚠️ API 离线'; return; }
  const host = location.hostname;
  $('#ipchip').textContent = s.ip || host;
  const on = Object.values(s.svc || {}).filter(Boolean).length;
  $('#svchip').textContent = `  ${on} 服务在线`;

  const memPct = s.mem_total ? Math.round(100 * s.mem_used / s.mem_total) : 0;
  $('#memb').style.width = memPct + '%';
  $('#memb').classList.toggle('hot', memPct > 85);
  $('#memt').textContent = `${fmtMB(s.mem_used)} / ${fmtMB(s.mem_total)} (${memPct}%)`;
  $('#upt').textContent = fmtUp(s.uptime_s);
  $('#loadt').textContent = '负载 ' + s.load;
  const dPct = s.disk_total ? Math.round(100 * s.disk_used / s.disk_total) : 0;
  $('#diskb').style.width = dPct + '%';
  $('#diskb').classList.toggle('hot', dPct > 90);
  $('#diskt').textContent = `${fmtMB(s.disk_used)} / ${fmtMB(s.disk_total)} (${dPct}%)`;

  $('#s-host').textContent = s.hostname;
  $('#s-ip').textContent = s.ip || '–';
  $('#s-ver').textContent = s.version;
  $('#s-up').textContent = fmtUp(s.uptime_s);
  $('#s-mem').textContent = `${fmtMB(s.mem_used)} / ${fmtMB(s.mem_total)}`;
  $('#s-disk').textContent = `${fmtMB(s.disk_used)} / ${fmtMB(s.disk_total)}`;
  $('#s-load').textContent = s.load;
  const names = { smbd: 'Samba', minidlnad: 'DLNA', aria2c: 'aria2', sshd: 'SSH', lighttpd: 'Web', filebrowser: '文件' };
  $('#s-svc').textContent = Object.entries(s.svc || {})
    .map(([k, v]) => `${names[k] || k}${v ? '✓' : '✗'}`).join('  ');
  $('#media-svc').textContent = '服务状态：minidlna ' + (s.svc.minidlnad ? '运行中 ✓' : '未运行 ✗');
  $('#a-ver').textContent = s.version;
  $('#smb-addr').textContent = `\\\\${host}\\root`;
  $('#smb-mount').textContent = `mount -t cifs //${host}/root /mnt -o user=root,pass=gopro`;

  /* 升级状态联动 */
  if (s.up_state !== upState) {
    upState = s.up_state;
    if (upState === 'running') { $('#uplog').hidden = false; toast('系统升级进行中…'); }
    if (upState === 'done') { $('#uplog').hidden = false; toast('升级完成，系统即将重启…', 8000); }
    if (upState === 'failed') { $('#uplog').hidden = false; toast('⚠ 升级失败，详见日志'); enableBtns(); }
  }
  if (upState === 'running' || upState === 'done') {
    const log = s.up_log || '';
    $('#uplog').textContent = log.replace(/\|/g, '\n') || '（暂无输出）';
    $('#uplog').scrollTop = 9e5;
  }
}
setInterval(poll, 4000); poll();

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
