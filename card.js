const API = 'http://127.0.0.1:8791/api/stats';
const $ = id => document.getElementById(id);
const t = (v, unit, d) => v == null ? '—' : (d ? Math.round(v) : v) + unit;

function setStatus(on) {
  const el = $('st');
  el.textContent = on ? 'ON' : 'OFF';
  el.className = 'st ' + (on ? 'on' : 'off');
}

function cls(temp, warn = 75, crit = 85) {
  if (temp == null) return '';
  if (temp >= crit) return ' crit';
  if (temp >= warn) return ' hot';
  return '';
}

async function tick() {
  let d;
  try {
    const r = await fetch(API, { cache: 'no-store' });
    if (!r.ok) throw 0;
    d = await r.json();
  } catch (e) {
    setStatus(false);
    $('pc-cpu').textContent = '…'; $('pc-cpu').className = 'val off';
    $('pc-ram').textContent = 'сервер не отвечает (stats-server.ps1)'; $('pc-ram').className = 'val off';
    $('pc-gpu').textContent = '—'; $('pc-gpu').className = 'val off';
    $('pc-ct').textContent = '';
    $('srv').textContent = 'нет связи…'; $('srv').className = 'val off';
    $('srv-cpu').innerHTML = '';
    return;
  }
  setStatus(true);
  const pc = d.pc || {};

  if (pc.online) {
    $('pc-cpu').textContent = Math.round(pc.cpu != null ? pc.cpu : 0) + '%';
    $('pc-cpu').className = 'val';
    $('pc-ct').textContent = pc.cpuTemp != null ? Math.round(pc.cpuTemp) + '°C' : '';
    const used = pc.ramUsedGB != null ? pc.ramUsedGB.toFixed(1) : '—';
    const tot = pc.ramTotalGB != null ? pc.ramTotalGB.toFixed(0) : '—';
    $('pc-ram').textContent = `${used} / ${tot} ГБ`;
    $('pc-ram').className = 'val';
    $('pc-gpu').textContent = pc.gpuTemp != null ? `${Math.round(pc.gpuTemp)}°C  ${pc.gpuUtil != null ? Math.round(pc.gpuUtil) + '%' : ''}` : '—';
    $('pc-gpu').className = 'val';
  } else {
    $('pc-cpu').textContent = '…сбор данных…'; $('pc-cpu').className = 'val off';
    $('pc-ram').textContent = '…'; $('pc-ram').className = 'val off';
    $('pc-gpu').textContent = '—'; $('pc-gpu').className = 'val off';
    $('pc-ct').textContent = '';
  }

  const sv = d.srv || {};
  if (sv.online && sv.gpus && sv.gpus.length) {
    const rows = sv.gpus.map(g =>
      `<div class="row gpu"><b>V${g.i}</b>` +
      `<span class="${cls(g.t)}">${Math.round(g.t)}°C</span>` +
      `<span>${Math.round(g.w)}W</span>` +
      `<span>${Math.round(g.u)}%</span></div>`).join('');
    $('srv').innerHTML = rows;
    $('srv').className = 'val';
    $('srv-cpu').innerHTML =
      `<span class="lbl">CPU</span><span>load ${sv.loadavg != null ? sv.loadavg : '—'}` +
      (sv.cpuTemp != null ? `  ${Math.round(sv.cpuTemp)}°C` : '') + '</span>';
  } else {
    $('srv').textContent = 'нет связи…';
    $('srv').className = 'val off';
    $('srv-cpu').innerHTML = '';
  }
}
tick();
setInterval(tick, 1000);