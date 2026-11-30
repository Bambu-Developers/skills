#!/usr/bin/env node
// build-evidence-report.mjs — Genera <salida>/reporte-evidencias.html: un solo archivo HTML
// autocontenido y navegable con TODA la evidencia de la corrida (por caso: request .http,
// headers de respuesta y body), filtros por estado/módulo y botón para copiar el .http.
//
// Uso:
//   node build-evidence-report.mjs <salida> [--titulo "Sistema X"] [--salida-html ruta.html] [--fragmento]
//
//   --fragmento   Omite <!doctype>/<html>/<head>/<body> (para publicarlo como Artifact).
//
// Lee: matriz-api.csv, .corrida.env (solo BASE_URL y ENTORNO), evidencias/*.log.ndjson y
// evidencias/<MODULO>/<ID>.{http,response,body}. NUNCA lee .auth/ ni .vars.env.
// La evidencia ya viene redactada por http-case.sh; aun así se aplica una segunda pasada que
// redacta cualquier JWT, Bearer literal o llave de AWS que se haya colado, y avisa por stderr.
//
// Sin dependencias: Node 18+.

import { readFileSync, writeFileSync, existsSync, readdirSync } from 'node:fs';
import { join, basename } from 'node:path';

const args = process.argv.slice(2);
if (args.length === 0 || args.includes('-h') || args.includes('--help')) {
  console.error('Uso: node build-evidence-report.mjs <salida> [--titulo "Sistema X"] [--salida-html ruta.html] [--fragmento]');
  process.exit(2);
}
const OUT = args[0];
const opt = (name) => { const i = args.indexOf(name); return i > 0 ? args[i + 1] : undefined; };
const FRAGMENT = args.includes('--fragmento');
const DEST = opt('--salida-html') ?? join(OUT, 'reporte-evidencias.html');
if (!existsSync(OUT)) { console.error(`error=no existe ${OUT}`); process.exit(2); }

const read = (p) => (existsSync(p) ? readFileSync(p, 'utf8') : '');
const MAX_BODY = 20000;

// --- Red de seguridad: redacción adicional -----------------------------------------------
let scrubbed = 0;
const SCRUB = [
  /eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}/g, // JWT
  /(?<=Bearer\s+)(?!\{\{|\*\*\*)[A-Za-z0-9._~+/=-]{8,}/g,          // Bearer literal
  /(?<=Basic\s+)(?!\{\{|\*\*\*)[A-Za-z0-9+/=]{8,}/g,                // Basic auth
  /AKIA[0-9A-Z]{16}/g,                                             // AWS access key
];
function scrub(text) {
  let t = text;
  for (const re of SCRUB) t = t.replace(re, () => { scrubbed++; return '***REDACTED***'; });
  return t;
}

// --- CSV (RFC 4180: comillas, comillas dobles, saltos de línea dentro de campos) ---------
function parseCsv(text) {
  const rows = []; let row = []; let field = ''; let q = false;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (q) {
      if (c === '"' && text[i + 1] === '"') { field += '"'; i++; }
      else if (c === '"') q = false;
      else field += c;
    } else if (c === '"') q = true;
    else if (c === ',') { row.push(field); field = ''; }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++;
      row.push(field); field = '';
      if (row.some((f) => f !== '')) rows.push(row);
      row = [];
    } else field += c;
  }
  row.push(field); if (row.some((f) => f !== '')) rows.push(row);
  if (rows.length === 0) return [];
  const [head, ...rest] = rows;
  return rest.map((r) => Object.fromEntries(head.map((h, i) => [h.trim(), (r[i] ?? '').trim()])));
}

function envValue(key) {
  const line = read(join(OUT, '.corrida.env')).split('\n').find((l) => l.startsWith(`${key}=`));
  return line ? line.slice(key.length + 1).trim() : '';
}

// --- Evidencia por request ----------------------------------------------------------------
const evDir = join(OUT, 'evidencias');
const steps = [];
if (existsSync(evDir)) {
  for (const f of readdirSync(evDir).filter((n) => n.endsWith('.log.ndjson')).sort()) {
    const mod = basename(f, '.log.ndjson');
    for (const line of read(join(evDir, f)).split('\n')) {
      if (!line.trim()) continue;
      let e; try { e = JSON.parse(line); } catch { continue; }
      const base = join(evDir, mod, e.id);
      const resp = read(`${base}.response`);
      const headers = resp.split('\n').filter((l) => !l.startsWith('# ')).join('\n').trim();
      let body = read(`${base}.body`);
      let bodyTrunc = false;
      if (body.length > MAX_BODY) { body = body.slice(0, MAX_BODY); bodyTrunc = true; }
      steps.push({
        id: e.id, modulo: mod, ts: e.ts, method: e.method, url: scrub(e.url ?? ''), status: e.status,
        ms: e.ms, esperado: e.esperado, match: e.match,
        http: scrub(read(`${base}.http`).trim()), headers: scrub(headers), body: scrub(body.trim()), bodyTrunc,
        archivo: `evidencias/${mod}/${e.id}.http`,
      });
    }
  }
}

// --- Casos: matriz + pasos ----------------------------------------------------------------
const matriz = parseCsv(read(join(OUT, 'matriz-api.csv')));
const used = new Set();
const cases = matriz.map((c) => {
  const own = steps.filter((s) => s.id === c.ID || s.id.startsWith(`${c.ID}.`));
  own.forEach((s) => used.add(s));
  return {
    id: c.ID, modulo: c.Modulo, metodo: c.Metodo, endpoint: c.Endpoint, titulo: c.Titulo, tipo: c.Tipo,
    prioridad: c.Prioridad, rol: c.Rol, estado: c.Estado || 'Pendiente', statusObtenido: c.Status_obtenido,
    tiempo: c.Tiempo_ms, esperado: c.Resultado_esperado, notas: scrub(c.Notas ?? ''), steps: own,
  };
});
const orphans = steps.filter((s) => !used.has(s));
if (matriz.length === 0) {
  // Sin matriz: un "caso" por id base (lo anterior al primer '.')
  const byBase = new Map();
  for (const s of orphans) {
    const b = s.id.split('.')[0];
    if (!byBase.has(b)) byBase.set(b, { id: b, modulo: s.modulo, metodo: s.method, endpoint: '', titulo: '', tipo: '', prioridad: '', rol: '', estado: 'Sin matriz', statusObtenido: s.status, tiempo: String(s.ms), esperado: '', notas: '', steps: [] });
    byBase.get(b).steps.push(s);
  }
  cases.push(...byBase.values()); orphans.length = 0;
}

const data = {
  titulo: opt('--titulo') ?? 'Corrida de pruebas de API',
  baseUrl: scrub(envValue('BASE_URL')), entorno: envValue('ENTORNO') || '—', latencia: Number(envValue('LATENCIA_MS') || 2000),
  generado: new Date().toISOString().replace('T', ' ').slice(0, 16) + ' UTC',
  cases, orphans,
};

// --- HTML ---------------------------------------------------------------------------------
const json = JSON.stringify(data).replace(/</g, '\\u003c');
const esc = (s) => String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));

const page = `<title>${esc(data.titulo)}</title>
<meta name="claude:viewport-fit-sides" content="cover">
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=IBM+Plex+Mono:wght@400;500&family=IBM+Plex+Sans:wght@400;500;600&display=swap">
<style>
/* Layout: consola de evidencia — resumen arriba, filtros, y una lista de casos por módulo que se despliega en request / respuesta / body. */
:root {
  --bg: #f4f6f9; --surface: #ffffff; --fg: #18202e; --muted: #5a6577; --line: #dce1e9; --code: #eef1f6;
  --accent: #2c54c9; --ok: #17794a; --ok-soft: #e2f2e9; --bad: #b8322c; --bad-soft: #f8e4e2;
  --warn: #9a5f00; --warn-soft: #f6ecd9; --idle: #677184; --idle-soft: #eceef2;
  --sans: "IBM Plex Sans", system-ui, -apple-system, "Segoe UI", sans-serif;
  --mono: "IBM Plex Mono", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
}
@media (prefers-color-scheme: dark) { :root:not([data-theme="light"]) {
  --bg: #10131a; --surface: #171b24; --fg: #e4e8ef; --muted: #98a2b3; --line: #2a303d; --code: #0c0f15;
  --accent: #86a2ff; --ok: #52c48c; --ok-soft: #173327; --bad: #ff8077; --bad-soft: #3b1d1c;
  --warn: #e3ac52; --warn-soft: #3a2c14; --idle: #a0a9b8; --idle-soft: #232834; color-scheme: dark; } }
:root[data-theme="dark"] {
  --bg: #10131a; --surface: #171b24; --fg: #e4e8ef; --muted: #98a2b3; --line: #2a303d; --code: #0c0f15;
  --accent: #86a2ff; --ok: #52c48c; --ok-soft: #173327; --bad: #ff8077; --bad-soft: #3b1d1c;
  --warn: #e3ac52; --warn-soft: #3a2c14; --idle: #a0a9b8; --idle-soft: #232834; color-scheme: dark; }
* { box-sizing: border-box; }
body { background: var(--bg); color: var(--fg); font: 15px/1.5 var(--sans); margin: 0; }
.wrap { max-width: 1180px; margin: 0 auto; padding-block: 28px 64px;
  padding-left: max(16px, env(safe-area-inset-left, 0px)); padding-right: max(16px, env(safe-area-inset-right, 0px));
  display: grid; gap: 24px; }
.mono { font-family: var(--mono); }
header.top { display: grid; gap: 10px; }
.eyebrow { font-size: 12px; letter-spacing: .08em; text-transform: uppercase; color: var(--muted); font-weight: 600; }
h1 { font-size: clamp(24px, 3.2vw, 32px); line-height: 1.15; margin: 0; font-weight: 600; text-wrap: balance; }
.meta { display: flex; flex-wrap: wrap; gap: 8px 18px; color: var(--muted); font-size: 13px; align-items: center; }
.meta .mono { color: var(--fg); overflow-wrap: anywhere; }
.env { font: 600 12px var(--mono); padding: 2px 8px; border-radius: 4px; background: var(--idle-soft); color: var(--fg); text-transform: uppercase; }
.env.prod { background: var(--bad-soft); color: var(--bad); }
.summary { display: grid; grid-template-columns: repeat(auto-fit, minmax(150px, 1fr)); gap: 1px; background: var(--line);
  border: 1px solid var(--line); border-radius: 8px; overflow: hidden; }
.stat { background: var(--surface); padding: 14px 16px; display: grid; gap: 2px; }
.stat b { font-size: 26px; font-weight: 600; font-variant-numeric: tabular-nums; }
.stat span { font-size: 13px; color: var(--muted); display: flex; align-items: center; gap: 6px; }
.dot { width: 8px; height: 8px; border-radius: 50%; background: var(--idle); flex: none; }
.dot.Passed { background: var(--ok); } .dot.Failed { background: var(--bad); } .dot.Blocked { background: var(--warn); }
.cover { height: 6px; border-radius: 3px; background: var(--idle-soft); overflow: hidden; display: flex; margin-top: 6px; }
.cover i { display: block; height: 100%; }
.toolbar { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
.toolbar input, .toolbar select { font: 14px var(--sans); color: var(--fg); background: var(--surface); border: 1px solid var(--line);
  border-radius: 6px; padding: 7px 10px; min-width: 0; }
.toolbar input { flex: 1 1 220px; }
.chip { font: 500 13px var(--sans); border: 1px solid var(--line); background: var(--surface); color: var(--fg);
  border-radius: 999px; padding: 5px 12px; cursor: pointer; display: inline-flex; gap: 6px; align-items: center; }
.chip[aria-pressed="true"] { border-color: var(--accent); box-shadow: inset 0 0 0 1px var(--accent); }
button:focus-visible, input:focus-visible, select:focus-visible, summary:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
.ghost { font: 500 13px var(--sans); background: none; border: 0; color: var(--accent); cursor: pointer; padding: 6px 4px; }
section.mod { display: grid; gap: 8px; }
section.mod h2 { font-size: 15px; margin: 8px 0 0; font-weight: 600; display: flex; gap: 10px; align-items: baseline; flex-wrap: wrap; }
section.mod h2 small { font-weight: 400; color: var(--muted); font-size: 13px; }
details.case { background: var(--surface); border: 1px solid var(--line); border-radius: 8px; min-width: 0; }
details.case[data-estado="Failed"] { border-left: 3px solid var(--bad); }
details.case[data-estado="Blocked"] { border-left: 3px solid var(--warn); }
details.case > summary { list-style: none; cursor: pointer; padding: 10px 14px; display: grid; gap: 4px 14px; align-items: center;
  grid-template-columns: 88px 150px minmax(0, 1fr) auto; }
details.case > summary::-webkit-details-marker { display: none; }
.badge { font: 600 11px var(--sans); letter-spacing: .04em; text-transform: uppercase; padding: 3px 8px; border-radius: 4px;
  text-align: center; background: var(--idle-soft); color: var(--idle); }
.badge.Passed { background: var(--ok-soft); color: var(--ok); } .badge.Failed { background: var(--bad-soft); color: var(--bad); }
.badge.Blocked { background: var(--warn-soft); color: var(--warn); }
.cid { font: 500 13px var(--mono); }
.what { min-width: 0; display: grid; }
.what .ep { font: 13px var(--mono); color: var(--muted); overflow-wrap: anywhere; }
.what .t { overflow-wrap: anywhere; }
.res { font: 13px var(--mono); color: var(--muted); text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums; }
.res .slow { color: var(--warn); }
.case-body { border-top: 1px solid var(--line); padding: 12px 14px 14px; display: grid; gap: 12px; min-width: 0; }
.facts { display: grid; grid-template-columns: max-content minmax(0, 1fr); gap: 4px 14px; font-size: 14px; }
.facts dt { color: var(--muted); } .facts dd { margin: 0; overflow-wrap: anywhere; }
.step { border: 1px solid var(--line); border-radius: 6px; min-width: 0; overflow: hidden; }
.step-h { display: flex; flex-wrap: wrap; gap: 6px 14px; align-items: center; padding: 8px 12px; background: var(--code); font: 13px var(--mono); }
.step-h .st { font-weight: 600; } .step-h .st.ok { color: var(--ok); } .step-h .st.bad { color: var(--bad); }
.step-h .url { color: var(--muted); overflow-wrap: anywhere; min-width: 0; flex: 1 1 260px; }
.panes { display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); }
.pane { min-width: 0; border-top: 1px solid var(--line); }
.pane + .pane { border-left: 1px solid var(--line); }
.pane-h { display: flex; justify-content: space-between; align-items: center; padding: 6px 12px; font-size: 12px; color: var(--muted);
  text-transform: uppercase; letter-spacing: .06em; font-weight: 600; }
pre { margin: 0; padding: 4px 12px 12px; font: 12.5px/1.55 var(--mono); white-space: pre; overflow: auto; max-height: 360px; }
.note { font-size: 13px; color: var(--muted); }
.empty { color: var(--muted); font-size: 14px; padding: 8px 0; }
footer { font-size: 13px; color: var(--muted); border-top: 1px solid var(--line); padding-top: 16px; max-width: 75ch; }
@media (max-width: 720px) {
  details.case > summary { grid-template-columns: auto minmax(0, 1fr); }
  .what { grid-column: 1 / -1; } .res { text-align: left; grid-column: 1 / -1; }
}
@media (prefers-reduced-motion: no-preference) { details.case > summary { transition: background .15s; } details.case > summary:hover { background: var(--code); } }
</style>
<div class="wrap">
  <header class="top">
    <div class="eyebrow">Evidencia de pruebas de API</div>
    <h1 id="titulo"></h1>
    <div class="meta" id="meta"></div>
  </header>
  <div class="summary" id="summary"></div>
  <div class="toolbar">
    <input id="q" type="search" placeholder="Buscar por ID, endpoint, título o nota" aria-label="Buscar casos">
    <div id="chips" style="display:flex;gap:6px;flex-wrap:wrap"></div>
    <select id="mod" aria-label="Filtrar por módulo"><option value="">Todos los módulos</option></select>
    <button class="ghost" id="toggle" type="button">Desplegar todo</button>
  </div>
  <main id="cases" style="display:grid;gap:20px;min-width:0"></main>
  <footer>Tokens, contraseñas, cookies y API keys están redactados (<span class="mono">***REDACTED***</span>). Para reproducir un caso,
    copia su bloque <span class="mono">.http</span> en REST Client o httpyac y define <span class="mono">BASE_URL</span> y el
    <span class="mono">TOKEN_&lt;ROL&gt;</span> de tu propio usuario de pruebas.</footer>
</div>
<script id="data" type="application/json">${json}</script>
<script>
(function () {
  var D = JSON.parse(document.getElementById('data').textContent);
  var ESTADOS = ['Passed', 'Failed', 'Blocked', 'Pendiente'];
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = text; return e; }

  document.getElementById('titulo').textContent = D.titulo;
  var meta = document.getElementById('meta');
  var env = el('span', 'env' + (D.entorno === 'prod' ? ' prod' : ''), D.entorno); meta.appendChild(env);
  if (D.baseUrl) meta.appendChild(el('span', 'mono', D.baseUrl));
  var nReq = D.cases.reduce(function (a, c) { return a + c.steps.length; }, 0) + D.orphans.length;
  meta.appendChild(el('span', null, nReq + ' requests'));
  meta.appendChild(el('span', null, 'Generado ' + D.generado));

  var count = {}; ESTADOS.forEach(function (s) { count[s] = 0; });
  D.cases.forEach(function (c) { count[c.estado] = (count[c.estado] || 0) + 1; });
  var total = D.cases.length, run = count.Passed + count.Failed + count.Blocked;
  var slow = D.cases.filter(function (c) { return c.steps.some(function (s) { return s.ms > D.latencia; }); }).length;
  var sum = document.getElementById('summary');
  function stat(n, label, dotCls) { var s = el('div', 'stat'); s.appendChild(el('b', null, String(n))); var sp = el('span');
    if (dotCls) sp.appendChild(el('i', 'dot ' + dotCls)); sp.appendChild(document.createTextNode(label)); s.appendChild(sp); return s; }
  var cov = stat(total ? Math.round(run * 100 / total) + '%' : '—', 'Cobertura (' + run + ' de ' + total + ')');
  var bar = el('div', 'cover');
  [['Passed', 'var(--ok)'], ['Failed', 'var(--bad)'], ['Blocked', 'var(--warn)']].forEach(function (p) {
    var i = el('i'); i.style.width = (total ? count[p[0]] * 100 / total : 0) + '%'; i.style.background = p[1]; bar.appendChild(i); });
  cov.appendChild(bar); sum.appendChild(cov);
  ESTADOS.forEach(function (s) { sum.appendChild(stat(count[s] || 0, s, s)); });
  sum.appendChild(stat(slow, 'Sobre ' + D.latencia + ' ms'));

  var filt = { estado: '', mod: '', q: '' };
  var chips = document.getElementById('chips');
  ['', 'Passed', 'Failed', 'Blocked', 'Pendiente'].forEach(function (s) {
    var b = el('button', 'chip'); b.type = 'button'; b.setAttribute('aria-pressed', s === '' ? 'true' : 'false');
    if (s) b.appendChild(el('i', 'dot ' + s)); b.appendChild(document.createTextNode(s || 'Todos'));
    b.onclick = function () { filt.estado = s; Array.prototype.forEach.call(chips.children, function (c) { c.setAttribute('aria-pressed', c === b ? 'true' : 'false'); }); apply(); };
    chips.appendChild(b);
  });
  var mods = []; D.cases.forEach(function (c) { if (mods.indexOf(c.modulo) < 0) mods.push(c.modulo); });
  var sel = document.getElementById('mod');
  mods.forEach(function (m) { var o = el('option', null, m); o.value = m; sel.appendChild(o); });
  sel.onchange = function () { filt.mod = sel.value; apply(); };
  document.getElementById('q').oninput = function (e) { filt.q = e.target.value.toLowerCase(); apply(); };

  function pane(title, text, copy) {
    var p = el('div', 'pane'), h = el('div', 'pane-h'); h.appendChild(el('span', null, title));
    if (copy) { var b = el('button', 'ghost', 'Copiar .http'); b.type = 'button';
      b.onclick = function () { var done = function () { b.textContent = 'Copiado'; setTimeout(function () { b.textContent = 'Copiar .http'; }, 1500); };
        try { navigator.clipboard.writeText(text).then(done, function () { selectPre(pre); }); } catch (e) { selectPre(pre); } };
      h.appendChild(b); }
    p.appendChild(h); var pre = el('pre', null, text || '(vacío)'); p.appendChild(pre); return p;
  }
  function selectPre(pre) { var r = document.createRange(); r.selectNodeContents(pre); var s = getSelection(); s.removeAllRanges(); s.addRange(r); }
  function stepView(s) {
    var w = el('div', 'step'), h = el('div', 'step-h');
    h.appendChild(el('span', null, s.id)); h.appendChild(el('span', null, s.method));
    h.appendChild(el('span', 'st ' + (s.match === 'si' ? 'ok' : s.match === 'no' ? 'bad' : ''), s.status + (s.esperado ? ' (esperado ' + s.esperado + ')' : '')));
    var ms = el('span', s.ms > D.latencia ? 'slow' : null, s.ms + ' ms'); if (s.ms > D.latencia) ms.style.color = 'var(--warn)'; h.appendChild(ms);
    h.appendChild(el('span', 'url', s.url));
    w.appendChild(h);
    var panes = el('div', 'panes');
    panes.appendChild(pane('Request · ' + s.archivo, s.http, true));
    panes.appendChild(pane('Respuesta', s.headers));
    panes.appendChild(pane('Body' + (s.bodyTrunc ? ' (recortado; completo en el archivo .body)' : ''), s.body));
    w.appendChild(panes); return w;
  }
  function caseView(c) {
    var d = el('details', 'case'); d.dataset.estado = c.estado;
    d.dataset.text = [c.id, c.metodo, c.endpoint, c.titulo, c.notas, c.tipo].join(' ').toLowerCase(); d.dataset.mod = c.modulo;
    var s = el('summary');
    s.appendChild(el('span', 'badge ' + c.estado, c.estado)); s.appendChild(el('span', 'cid', c.id));
    var w = el('span', 'what'); w.appendChild(el('span', 't', c.titulo || '—'));
    w.appendChild(el('span', 'ep', [c.metodo, c.endpoint].filter(Boolean).join(' ') + (c.tipo ? '  ·  ' + c.tipo : '') + (c.rol ? '  ·  rol ' + c.rol : '')));
    s.appendChild(w);
    var r = el('span', 'res'); r.appendChild(document.createTextNode((c.statusObtenido || '—') + '  '));
    var t = el('span', Number(c.tiempo) > D.latencia ? 'slow' : null, c.tiempo ? c.tiempo + ' ms' : ''); r.appendChild(t); s.appendChild(r);
    d.appendChild(s);
    var b = el('div', 'case-body'), dl = el('dl', 'facts');
    [['Esperado', c.esperado], ['Notas', c.notas], ['Prioridad', c.prioridad]].forEach(function (p) {
      if (!p[1]) return; dl.appendChild(el('dt', null, p[0])); dl.appendChild(el('dd', null, p[1])); });
    b.appendChild(dl);
    if (c.steps.length === 0) b.appendChild(el('div', 'empty', c.estado === 'Pendiente' ? 'Aún no se ejecuta.' : 'Sin requests registradas para este caso.'));
    c.steps.forEach(function (st) { b.appendChild(stepView(st)); });
    d.appendChild(b); return d;
  }
  var host = document.getElementById('cases');
  mods.forEach(function (m) {
    var sec = el('section', 'mod'); sec.dataset.mod = m;
    var cs = D.cases.filter(function (c) { return c.modulo === m; });
    var h = el('h2', null, m), small = el('small');
    var p = cs.filter(function (c) { return c.estado === 'Passed'; }).length;
    small.textContent = p + ' de ' + cs.length + ' passed'; h.appendChild(small); sec.appendChild(h);
    cs.forEach(function (c) { sec.appendChild(caseView(c)); }); host.appendChild(sec);
  });
  if (D.orphans.length) {
    var sec = el('section', 'mod'); var h = el('h2', null, 'Requests fuera de la matriz');
    h.appendChild(el('small', null, 'preparación de tokens y exploración')); sec.appendChild(h);
    D.orphans.forEach(function (s) { sec.appendChild(stepView(s)); }); host.appendChild(sec);
  }
  if (!D.cases.length && !D.orphans.length) host.appendChild(el('p', 'empty', 'No hay evidencia en esta carpeta todavía.'));

  function apply() {
    Array.prototype.forEach.call(host.querySelectorAll('section.mod'), function (sec) {
      var any = false;
      Array.prototype.forEach.call(sec.querySelectorAll('details.case'), function (d) {
        var ok = (!filt.estado || d.dataset.estado === filt.estado) && (!filt.mod || d.dataset.mod === filt.mod) && (!filt.q || d.dataset.text.indexOf(filt.q) >= 0);
        d.hidden = !ok; if (ok) any = true; });
      sec.hidden = sec.querySelector('details.case') ? !any : !!(filt.estado || filt.mod || filt.q);
    });
  }
  var open = false;
  document.getElementById('toggle').onclick = function (e) { open = !open; e.target.textContent = open ? 'Contraer todo' : 'Desplegar todo';
    Array.prototype.forEach.call(host.querySelectorAll('details.case'), function (d) { if (!d.hidden) d.open = open; }); };
})();
</script>`;

const html = FRAGMENT ? page : `<!doctype html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
${page.slice(0, page.indexOf('<div class="wrap">'))}</head>
<body>
${page.slice(page.indexOf('<div class="wrap">'))}
</body>
</html>`;

writeFileSync(DEST, html);
if (scrubbed > 0) console.error(`aviso=se redactaron ${scrubbed} valores sensibles que no venían redactados en la evidencia; revisa cómo se generaron`);
console.log(`reporte=${DEST}`);
console.log(`casos=${cases.length}`);
console.log(`requests=${steps.length}`);
