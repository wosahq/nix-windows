// nix-windows docs: routing, option search, guides, command palette.
{
  const D = window.NW_DOCS || { guides: [], options: [], built: '' };
  const $ = (s, el = document) => el.querySelector(s);
  const $$ = (s, el = document) => [...el.querySelectorAll(s)];
  const app = $('#app');
  const esc = s => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  const oid = n => 'opt-' + n.replace(/[^A-Za-z0-9]+/g, '-').replace(/^-|-$/g, '');
  const store = { get(k) { try { return localStorage.getItem(k) } catch { return null } }, set(k, v) { try { localStorage.setItem(k, v) } catch { } } };

  // ---------------------------------------------------------------- areas
  const AREAS = [
    { id: 'display', name: 'Screens', guide: 'screens', test: n => n.startsWith('display.') || n.startsWith('windows.defaults.theme'),
      blurb: 'Wallpaper, accent colour, resolution, refresh rate, rotation, scaling.',
      icon: '<rect x="6" y="9" width="32" height="21" rx="3" fill="#7ebae4"/><path d="M6 25l9-7 7 5 6-4 10 7v1a3 3 0 0 1-3 3H9a3 3 0 0 1-3-3z" fill="#3f63b5"/><circle cx="31" cy="15" r="3" fill="#ff6f4f"/><path d="M17 35h10" stroke="currentColor" stroke-width="3" stroke-linecap="round"/>' },
    { id: 'taskbar', name: 'Taskbar & dock', guide: 'taskbar-dock', test: n => /^windows\.defaults\.(taskbar|start)/.test(n),
      blurb: 'Pinned apps, auto-hide, alignment, multi-monitor taskbars, Start.',
      icon: '<rect x="4" y="28" width="36" height="10" rx="3" fill="#3f63b5"/><rect x="9" y="31" width="4" height="4" rx="1" fill="#fff"/><rect x="16" y="31" width="4" height="4" rx="1" fill="#7ebae4"/><rect x="23" y="31" width="4" height="4" rx="1" fill="#ff6f4f"/><rect x="30" y="31" width="4" height="4" rx="1" fill="#fff"/><rect x="10" y="6" width="24" height="17" rx="3" fill="#7ebae4"/>' },
    { id: 'desktop', name: 'Windows & input', guide: 'windows-desktop', test: n => /^windows\.defaults\.(windowManagement|virtualDesktops|effects|explorer|input|privacy)/.test(n),
      blurb: 'Snap layouts, Alt+Tab, Explorer, keyboard, mouse, privacy.',
      icon: '<rect x="4" y="6" width="17" height="32" rx="3" fill="#3f63b5"/><rect x="23" y="6" width="17" height="15" rx="3" fill="#7ebae4"/><rect x="23" y="23" width="17" height="15" rx="3" fill="#ff6f4f"/>' },
    { id: 'apps', name: 'Apps & Nix packages', guide: 'apps-packages', test: n => n.startsWith('windows.winget') || n.startsWith('nix.'),
      blurb: 'winget apps, packages built by nova-nix, nix.conf.',
      icon: '<path d="M22 4l16 9v18l-16 9-16-9V13z" fill="#3f63b5"/><path d="M6 13l16 9 16-9M22 22v18" stroke="#7ebae4" stroke-width="3" fill="none"/>' },
    { id: 'files', name: 'Files & shell', guide: 'dotfiles-shell', test: n => /^(windows\.files|programs\.|environment\.)/.test(n),
      blurb: 'Dotfiles, the PowerShell profile, environment variables, PATH.',
      icon: '<path d="M8 4h18l10 10v26H8z" fill="#7ebae4"/><path d="M26 4v10h10" fill="#3f63b5"/><path d="M14 24l5 4-5 4M22 32h7" stroke="#0f1a33" stroke-width="3" fill="none" stroke-linecap="round" stroke-linejoin="round"/>' },
    { id: 'power', name: 'Power', guide: 'power', test: n => n.startsWith('power.'),
      blurb: 'Power plans, screen-off and sleep timers, lid, brightness.',
      icon: '<rect x="6" y="12" width="28" height="20" rx="4" fill="#3f63b5"/><rect x="35" y="18" width="4" height="8" rx="1" fill="#3f63b5"/><path d="M22 15l-6 8h6l-3 7 8-10h-6l3-5z" fill="#ffd25e"/>' },
    { id: 'system', name: 'System', guide: 'system', test: () => true,
      blurb: 'Any registry value, services, optional features, scripts.',
      icon: '<circle cx="22" cy="22" r="9" fill="none" stroke="#3f63b5" stroke-width="6" stroke-dasharray="5 3.4"/><circle cx="22" cy="22" r="5" fill="#ff6f4f"/>' },
  ];
  const areaOf = n => AREAS.find(a => a.test(n));

  // ---------------------------------------------------------------- search
  // everyday words -> the words the options use
  const SYN = {
    dock: ['taskbar', 'pins'], background: ['wallpaper'], hz: ['refresh'], fps: ['refresh'], resolution: ['monitors', 'resolution'],
    monitor: ['display', 'monitors'], screen: ['display', 'screen'], dark: ['theme', 'mode'], light: ['theme', 'mode'],
    colour: ['color', 'accent'], color: ['accent', 'color'], sleep: ['sleep', 'power'], battery: ['dc', 'power'],
    app: ['winget', 'packages'], apps: ['winget', 'packages'], install: ['winget', 'packages'], program: ['winget'],
    pin: ['pins'], pinned: ['pins'], env: ['environment', 'variables'], dotfile: ['files'], dotfiles: ['files'],
    alias: ['aliases', 'powershell'], profile: ['powershell'], shell: ['powershell'], startup: ['services', 'startup'],
    mouse: ['input', 'mouse'], keyboard: ['input', 'keyboard'], cursor: ['cursor'], dpi: ['scaling'], zoom: ['scaling', 'text'],
    lockscreen: ['lock'], wsl: ['features'], feature: ['features', 'optional'], reg: ['registry'], regedit: ['registry'],
    rotate: ['orientation'], portrait: ['orientation'], brightness: ['brightness'], lid: ['lid'], hibernation: ['hibernate'],
    hidden: ['hidden', 'autohide'], autohide: ['autohide', 'auto', 'hide'], clock: ['clock'], seconds: ['clock', 'seconds'],
    animation: ['animations', 'effects'], snap: ['snap'], desktops: ['virtual'], alttab: ['alt', 'tab'],
  };
  const words = n => n.replace(/([a-z0-9])([A-Z])/g, '$1 $2').replace(/[.<>*_]/g, ' ').toLowerCase();
  for (const o of D.options) { o._n = o.name.toLowerCase(); o._w = ' ' + words(o.name) + ' '; o._d = (o.description || '').toLowerCase(); o._a = areaOf(o.name).id; }

  const termsOf = q => q.toLowerCase().split(/[\s.,]+/).filter(Boolean);
  function termScore(o, t) {
    if (o._w.includes(' ' + t)) return 14;
    if (o._n.includes(t)) return 9;
    if (o._d.includes(t)) return 3;
    return 0;
  }
  function score(o, terms) {
    let s = 0;
    for (const t of terms) {
      let best = termScore(o, t);
      for (const alt of SYN[t] || []) best = Math.max(best, termScore(o, alt) - 1);
      if (!best) return 0;
      s += best;
    }
    const last = o._n.split('.').pop();
    if (terms.some(t => last.startsWith(t))) s += 6;
    return s - o.name.length / 200;
  }
  function searchOptions(q, area) {
    const terms = termsOf(q);
    let list = D.options.filter(o => !area || o._a === area);
    if (!terms.length) return list.map(o => ({ o, s: 0 }));
    return list.map(o => ({ o, s: score(o, terms) })).filter(r => r.s > 0).sort((a, b) => b.s - a.s);
  }
  function mark(text, q) {
    const terms = termsOf(q).flatMap(t => [t, ...(SYN[t] || [])]).filter(t => t.length > 1);
    let h = esc(text);
    if (!terms.length) return h;
    const re = new RegExp('(' + terms.map(t => esc(t).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|') + ')', 'gi');
    return h.replace(/(<[^>]*>)|([^<]+)/g, (m, tag, txt) => tag || txt.replace(re, '<mark>$1</mark>'));
  }

  // highlighted one-liner with `code` spans
  const fmt = (text, q) => mark(text, q).replace(/`([^`]+)`/g, '<code>$1</code>');

  // ---------------------------------------------------------------- markdown-lite for descriptions
  const md = s => esc(s).split(/\n\n+/).map(p => '<p>' + p.replace(/`([^`]+)`/g, '<code>$1</code>').replace(/\*([^*\s][^*]*)\*/g, '<em>$1</em>') + '</p>').join('');

  // ---------------------------------------------------------------- syntax highlighting
  const RULES = {
    nix: [
      ['c', /#[^\n]*/y], ['s', /''[\s\S]*?''(?![$'\\])/y], ['s', /"(?:\\.|[^"\\])*"/y],
      ['k', /\b(?:let|in|with|rec|inherit|if|then|else|import|assert)\b/y], ['n', /\b(?:true|false|null|\d+)\b/y],
      ['f', /\b(?:lib|nwLib|builtins|config)\b/y], ['s', /\.{0,2}\/[\w./-]+/y],
      ['a', /[A-Za-z_][\w'-]*(?=(?:\.[\w"<>'-]+)*\s*=(?!=))/y],
    ],
    powershell: [
      ['c', /#[^\n]*/y], ['s', /'[^']*'|"(?:`.|[^"`])*"/y], ['a', /\$[\w:]+/y],
      ['f', /\b[A-Z][a-z]+-[A-Z][A-Za-z]+\b/y], ['k', /\b(?:nix-windows|nova-nix|winget|powercfg|powershell|node)\b/y], ['n', /(?<![\w-])-[A-Za-z][\w]*/y],
    ],
  };
  RULES.text = [];
  function hl(code, lang) {
    const rules = RULES[lang] || RULES.text;
    let out = '', plain = '', i = 0;
    outer: while (i < code.length) {
      for (const [cls, re] of rules) {
        re.lastIndex = i;
        const m = re.exec(code);
        if (m && m[0].length) { out += esc(plain) + `<span class="t-${cls}">${esc(m[0])}</span>`; plain = ''; i += m[0].length; continue outer; }
      }
      plain += code[i++];
    }
    return out + esc(plain);
  }
  function decorate(root) {
    for (const pre of $$('pre', root)) {
      const code = $('code', pre) || pre;
      const lang = (code.className.match(/lang-(\w+)/) || [])[1] || pre.dataset.lang || 'text';
      const text = code.textContent;
      code.innerHTML = hl(text, lang);
      if (!$('.copy', pre)) {
        const b = document.createElement('button');
        b.className = 'copy'; b.type = 'button'; b.textContent = 'Copy';
        b.addEventListener('click', async () => {
          try { await navigator.clipboard.writeText(text); b.textContent = 'Copied'; } catch { b.textContent = 'Select and copy'; }
          setTimeout(() => (b.textContent = 'Copy'), 1500);
        });
        pre.appendChild(b);
      }
    }
  }

  // ---------------------------------------------------------------- home
  const DESK = `
<svg class="desk" viewBox="0 0 640 440" role="img" aria-label="A Windows desktop configured from configuration.nix: wallpaper, an editor window, and a taskbar with pinned apps">
  <defs>
    <linearGradient id="sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#9fd0f2"/><stop offset="1" stop-color="#4a74c9"/></linearGradient>
    <linearGradient id="hill1" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3a5fae"/><stop offset="1" stop-color="#26427f"/></linearGradient>
    <linearGradient id="hill2" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2a4a92"/><stop offset="1" stop-color="#1a2f60"/></linearGradient>
    <clipPath id="scr"><rect x="34" y="28" width="572" height="330" rx="8"/></clipPath>
  </defs>
  <rect x="280" y="372" width="80" height="40" fill="#1b2540"/>
  <path d="M220 412h200a10 10 0 0 1 10 10H210a10 10 0 0 1 10-10z" fill="#141d33"/>
  <rect x="20" y="14" width="600" height="358" rx="18" fill="#141d33"/>
  <rect x="20" y="14" width="600" height="6" rx="3" fill="#27365c"/>
  <g clip-path="url(#scr)">
    <rect x="34" y="28" width="572" height="330" fill="url(#sky)"/>
    <circle cx="500" cy="92" r="30" fill="#ffe08a"/><circle cx="500" cy="92" r="44" fill="#ffe08a" opacity=".18"/>
    <path d="M34 250C120 200 190 215 270 240S420 200 606 230V358H34z" fill="#6f97d8" opacity=".75"/>
    <path d="M34 280C140 240 230 300 330 270S500 245 606 268V358H34z" fill="url(#hill1)"/>
    <path d="M34 312C160 292 260 330 380 306S540 300 606 314V358H34z" fill="url(#hill2)"/>
    <g class="win" style="--d:.15s">
      <rect x="64" y="56" width="318" height="196" rx="10" fill="#0f1a33" opacity=".96"/>
      <rect x="64" y="56" width="318" height="26" rx="10" fill="#1c2a4d"/><rect x="64" y="72" width="318" height="10" fill="#1c2a4d"/>
      <circle cx="80" cy="69" r="4" fill="#ff6f4f"/><circle cx="93" cy="69" r="4" fill="#ffd25e"/><circle cx="106" cy="69" r="4" fill="#7ee0a1"/>
      <text x="124" y="73" fill="#9fb3d9" font-size="11" font-family="JetBrains Mono,Consolas,monospace">configuration.nix</text>
      <g font-family="JetBrains Mono,Consolas,monospace" font-size="11.5">
        <text class="ln" style="--d:.5s" x="80" y="104"><tspan fill="#8cc8ff">display.wallpaper.image</tspan><tspan fill="#dbe6ff"> = </tspan><tspan fill="#a6e3a1">./hills.jpg</tspan><tspan fill="#dbe6ff">;</tspan></text>
        <text class="ln" style="--d:.7s" x="80" y="124"><tspan fill="#8cc8ff">display.monitors.primary</tspan><tspan fill="#dbe6ff"> = {</tspan></text>
        <text class="ln" style="--d:.9s" x="96" y="142"><tspan fill="#8cc8ff">refreshRate</tspan><tspan fill="#dbe6ff"> = </tspan><tspan fill="#f9d38a">165</tspan><tspan fill="#dbe6ff">; };</tspan></text>
        <text class="ln" style="--d:1.1s" x="80" y="164"><tspan fill="#8cc8ff">windows.defaults.theme.mode</tspan><tspan fill="#dbe6ff"> = </tspan><tspan fill="#a6e3a1">"dark"</tspan><tspan fill="#dbe6ff">;</tspan></text>
        <text class="ln" style="--d:1.3s" x="80" y="186"><tspan fill="#8cc8ff">windows.defaults.taskbar.pins</tspan><tspan fill="#dbe6ff"> = [</tspan></text>
        <text class="ln" style="--d:1.5s" x="96" y="204"><tspan fill="#a6e3a1">"Microsoft.Windows.Explorer"</tspan></text>
        <text class="ln" style="--d:1.7s" x="96" y="222"><tspan fill="#a6e3a1">"Microsoft.WindowsTerminal…"</tspan><tspan fill="#dbe6ff"> ];</tspan></text>
      </g>
    </g>
    <g class="win" style="--d:.35s">
      <rect x="404" y="150" width="178" height="112" rx="10" fill="#f4f7fc" opacity=".97"/>
      <text x="420" y="176" fill="#0f1a33" font-size="13" font-weight="700" font-family="Sora,Segoe UI,sans-serif">Display</text>
      <rect x="420" y="188" width="146" height="26" rx="6" fill="#e3ebf7"/>
      <text x="430" y="205" fill="#2e4f9b" font-size="11.5" font-family="Inter,Segoe UI,sans-serif">2560 × 1440 · 165 Hz</text>
      <rect x="420" y="222" width="146" height="26" rx="6" fill="#e3ebf7"/>
      <text x="430" y="239" fill="#2e4f9b" font-size="11.5" font-family="Inter,Segoe UI,sans-serif">Dark mode · accent</text>
      <circle cx="552" cy="235" r="6" fill="#ff6f4f"/>
    </g>
    <rect x="34" y="324" width="572" height="34" fill="#0d1630" opacity=".82"/>
    <g class="dock">
      <g class="ic" style="--d:1.9s"><rect x="244" y="330" width="22" height="22" rx="5" fill="#26365e"/><rect x="249" y="335" width="5.5" height="5.5" fill="#7ebae4"/><rect x="256" y="335" width="5.5" height="5.5" fill="#7ebae4"/><rect x="249" y="342" width="5.5" height="5.5" fill="#7ebae4"/><rect x="256" y="342" width="5.5" height="5.5" fill="#7ebae4"/></g>
      <g class="ic" style="--d:2s"><rect x="276" y="330" width="22" height="22" rx="5" fill="#26365e"/><path d="M280 337h6l2 2h7v9h-15z" fill="#ffd25e"/></g>
      <g class="ic" style="--d:2.1s"><rect x="308" y="330" width="22" height="22" rx="5" fill="#26365e"/><rect x="311" y="334" width="16" height="14" rx="2" fill="#0f1a33"/><path d="M314 338l3 3-3 3M319 345h4" stroke="#7ee0a1" stroke-width="1.6" fill="none"/></g>
      <g class="ic" style="--d:2.2s"><rect x="340" y="330" width="22" height="22" rx="5" fill="#26365e"/><circle cx="351" cy="341" r="7" fill="#3f9bd8"/><path d="M345 343c3-6 11-6 13 0" stroke="#7ee0a1" stroke-width="2" fill="none"/></g>
      <g class="ic" style="--d:2.3s"><rect x="372" y="330" width="22" height="22" rx="5" fill="#26365e"/><path d="M378 336l8 5-8 5zM386 336v10" stroke="#5aa9ff" stroke-width="2" fill="none" stroke-linejoin="round"/></g>
      <rect x="282" y="354" width="10" height="2" rx="1" fill="#7ebae4"/><rect x="314" y="354" width="10" height="2" rx="1" fill="#7ebae4"/>
    </g>
    <text x="568" y="345" fill="#dbe6ff" font-size="10.5" font-family="Inter,Segoe UI,sans-serif" text-anchor="end">12:00:00</text>
  </g>
</svg>`;

  function home() {
    const counts = Object.fromEntries(AREAS.map(a => [a.id, D.options.filter(o => o._a === a.id).length]));
    app.innerHTML = `
<section class="hero">
  <div class="in">
    <div>
      <h1>Your Windows PC, declared in Nix.</h1>
      <p class="lead">Wallpaper, monitors, the taskbar dock, apps, dotfiles, power and the registry in one <code>configuration.nix</code>. Run one switch; roll back anything. Native Nix, no WSL.</p>
      <form class="hsearch" id="hform" role="search">
        <svg width="20" height="20" viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="7" stroke="currentColor" stroke-width="2" fill="none"/><path d="M20 20l-4-4" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>
        <label for="hq" class="vh">Search options</label>
        <input id="hq" type="search" placeholder="Search ${D.options.length} options: try “dock”, “wallpaper”, “hz”" autocomplete="off" spellcheck="false">
        <button type="submit">Search</button>
      </form>
      <div class="cta"><a class="p" href="#guide-getting-started">Get started</a><a class="s" href="#options">Browse all options</a></div>
    </div>
    <div>${DESK}</div>
  </div>
</section>

<section class="band">
  <div class="in">
    <h2>Everything you'd click through Settings for</h2>
    <p class="sub">Each area has a guide and its own slice of the option reference. Remove a line and switch again: the old setting comes back.</p>
    <div class="areas">
      ${AREAS.map((a, i) => `
      <a class="area rise" style="--i:${i}" href="#guide-${a.guide}">
        <svg viewBox="0 0 44 44" aria-hidden="true">${a.icon}</svg>
        <div><h3>${a.name}</h3><p>${a.blurb}</p><span class="cnt">${counts[a.id]} options</span></div>
      </a>`).join('')}
    </div>
  </div>
</section>

<section class="band alt">
  <div class="in">
    <h2>One switch, four steps</h2>
    <p class="sub">nova-nix evaluates your configuration with the real NixOS module system; a PowerShell activator applies only the differences, and keeps what it needs to undo them.</p>
    <div class="steps">
      <div class="step rise" style="--i:0"><b>Evaluate</b><span>nova-nix runs <code>lib.evalModules</code> on your configuration.</span></div>
      <div class="step rise" style="--i:1"><b>Plan</b><span>Options become plain data: registry, files, modes, packages.</span></div>
      <div class="step rise" style="--i:2"><b>Record</b><span>The plan is saved as generation <i>N</i>, ready for rollback.</span></div>
      <div class="step rise" style="--i:3"><b>Activate</b><span>Only differences are applied; UAC once for machine-wide parts.</span></div>
    </div>
  </div>
</section>

<section class="band">
  <div class="in split">
    <div>
      <h2>Start in a minute</h2>
      <p class="sub">The installer fetches nova-nix, checks its checksum, and writes a starter configuration. No Administrator needed.</p>
      <div class="cta"><a class="p" href="#guide-getting-started">Read the guide</a><a class="s dark" href="#guide-how-it-works">How it works</a></div>
    </div>
<pre><code class="lang-powershell">powershell -ExecutionPolicy Bypass -File .\\install.ps1
nix-windows doctor
nix-windows switch -DryRun
nix-windows switch
nix-windows rollback   # changed your mind</code></pre>
  </div>
</section>`;
    decorate(app);
    $('#hform').addEventListener('submit', e => { e.preventDefault(); goOptions($('#hq').value); });
    $('#hq').addEventListener('input', e => { if (e.target.value.length >= 2) goOptions(e.target.value, true); });
  }

  // ---------------------------------------------------------------- options
  let query = store.get('nw-q') || '';
  let area = '';
  function goOptions(q, keepTyping) {
    query = q; store.set('nw-q', q);
    if (location.hash !== '#options') location.hash = 'options'; else options();
    if (keepTyping) requestAnimationFrame(() => { const i = $('#oq'); if (i) { i.focus(); i.setSelectionRange(i.value.length, i.value.length); } });
  }

  function optionRow(o, idx, open) {
    const a = areaOf(o.name);
    const short = (o.description || '').split(/(?<=\.)\s|\n/)[0];
    return `
<div class="opt${open ? ' open' : ''}" id="${oid(o.name)}" style="--i:${Math.min(idx, 24)}">
  <button class="row" type="button" aria-expanded="${open}">
    <span class="nm">${mark(o.name, query)}</span>
    <span class="tag tag-${a.id}">${a.name}</span>
    <span class="sd">${fmt(short, query)}</span>
    <svg class="chev" width="18" height="18" viewBox="0 0 24 24" aria-hidden="true"><path d="M6 9l6 6 6-6" stroke="currentColor" stroke-width="2" fill="none" stroke-linecap="round"/></svg>
  </button>
  <div class="more"><div>
    <div class="desc">${md(o.description || '')}</div>
    <dl>
      <dt>Type</dt><dd>${esc(o.type)}</dd>
      ${o.default != null ? `<dt>Default</dt><dd><code>${esc(o.default)}</code></dd>` : ''}
      ${o.readOnly ? '<dt>Read-only</dt><dd>yes</dd>' : ''}
      <dt>Declared in</dt><dd>${o.declarations.map(d => `<code>${esc(d)}</code>`).join(' ')}</dd>
    </dl>
    ${o.example != null ? `<div class="exl">Example</div><pre><code class="lang-nix">${esc(o.example)}</code></pre>` : ''}
    <div class="acts">
      <button type="button" class="mini" data-copy="${esc(o.name)}">Copy name</button>
      <a class="mini" href="#${oid(o.name)}">Link</a>
      <a class="mini" href="#guide-${a.guide}">${a.name} guide</a>
    </div>
  </div></div>
</div>`;
  }

  function options(focusId) {
    app.innerHTML = `
<div class="opage">
  <div class="ohero">
    <h1>Options</h1>
    <form class="hsearch big" id="oform" role="search">
      <svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true"><circle cx="11" cy="11" r="7" stroke="currentColor" stroke-width="2" fill="none"/><path d="M20 20l-4-4" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg>
      <label for="oq" class="vh">Search options</label>
      <input id="oq" type="search" value="${esc(query)}" placeholder="Search options: wallpaper, refresh rate, pins, dark mode…" autocomplete="off" spellcheck="false">
      <kbd>/</kbd>
    </form>
    <div class="chips" id="chips"></div>
  </div>
  <div class="olist">
    <div class="count" id="count"></div>
    <div id="results"></div>
  </div>
</div>`;
    const input = $('#oq');
    const draw = (open) => {
      const all = searchOptions(query, '');
      const counts = {};
      for (const r of all) counts[r.o._a] = (counts[r.o._a] || 0) + 1;
      $('#chips').innerHTML = `<button type="button" data-a="" class="${area ? '' : 'on'}">All <span>${all.length}</span></button>` +
        AREAS.map(a => `<button type="button" data-a="${a.id}" class="${area === a.id ? 'on' : ''}" ${counts[a.id] ? '' : 'disabled'}>${a.name} <span>${counts[a.id] || 0}</span></button>`).join('');
      const res = area ? all.filter(r => r.o._a === area) : all;
      $('#count').textContent = query ? `${res.length} option${res.length === 1 ? '' : 's'} for “${query}”` : `${res.length} options`;
      $('#results').innerHTML = res.length
        ? res.map((r, i) => optionRow(r.o, i, open ? oid(r.o.name) === open : res.length === 1)).join('')
        : `<div class="none"><b>No options match “${esc(query)}”.</b><span>Try a broader word, or search the guides with Ctrl K.</span></div>`;
      decorate($('#results'));
    };
    input.addEventListener('input', () => { query = input.value; store.set('nw-q', query); draw(); });
    $('#oform').addEventListener('submit', e => { e.preventDefault(); const f = $('.opt .row'); if (f) f.click(); });
    $('#chips').addEventListener('click', e => { const b = e.target.closest('button'); if (!b) return; area = b.dataset.a; draw(); });
    $('#results').addEventListener('click', async e => {
      const row = e.target.closest('.row');
      if (row) { const o = row.parentElement; const on = !o.classList.contains('open'); o.classList.toggle('open', on); row.setAttribute('aria-expanded', on); return; }
      const c = e.target.closest('[data-copy]');
      if (c) { try { await navigator.clipboard.writeText(c.dataset.copy); c.textContent = 'Copied'; } catch { c.textContent = 'Select the name to copy'; } setTimeout(() => (c.textContent = 'Copy name'), 1400); }
    });
    if (focusId) {
      query = ''; input.value = ''; area = '';
      draw(focusId);
      const el = document.getElementById(focusId);
      if (el) { el.scrollIntoView({ block: 'center' }); el.classList.add('hit'); }
    } else {
      draw();
      if (matchMedia('(min-width: 700px)').matches) input.focus();
    }
  }

  // ---------------------------------------------------------------- guides
  function guide(slug) {
    const i = D.guides.findIndex(g => g.slug === slug);
    if (i < 0) return home();
    const g = D.guides[i];
    const groups = [...new Set(D.guides.map(x => x.group))];
    const side = groups.map(gr => `<h4>${esc(gr)}</h4>` + D.guides.filter(x => x.group === gr).map(x => `<a href="#guide-${x.slug}" class="${x.slug === slug ? 'on' : ''}">${esc(x.title)}</a>`).join('')).join('');
    const prev = D.guides[i - 1], next = D.guides[i + 1];
    const related = AREAS.find(a => a.guide === slug);
    app.innerHTML = `
<div class="docs">
  <nav class="side" aria-label="Guides">${side}</nav>
  <div>
    <nav class="mobnav" aria-label="Guides">${D.guides.map(x => `<a href="#guide-${x.slug}" class="${x.slug === slug ? 'on' : ''}">${esc(x.title)}</a>`).join('')}</nav>
    <article class="fade">
      <div class="crumb">${esc(g.group)}</div>
      ${g.html}
      ${related ? `<aside class="note">All ${related.name.toLowerCase()} options, searchable: <a href="#options" data-area="${related.id}">open them in the option reference</a>.</aside>` : ''}
      <div class="pn">
        ${prev ? `<a href="#guide-${prev.slug}"><small>Previous</small>${esc(prev.title)}</a>` : '<span></span>'}
        ${next ? `<a href="#guide-${next.slug}" style="text-align:right"><small>Next</small>${esc(next.title)}</a>` : '<span></span>'}
      </div>
    </article>
  </div>
  <nav class="toc" aria-label="On this page"><b>On this page</b>${g.toc.map(t => `<a href="#" data-to="${t.id}" class="l${t.level}">${esc(t.text)}</a>`).join('')}</nav>
</div>`;
    // link plain option names in code to the reference
    for (const c of $$('article code', app)) {
      const o = D.options.find(x => x.name === c.textContent);
      if (o && !c.closest('a,pre')) { const a = document.createElement('a'); a.href = '#' + oid(o.name); c.replaceWith(a); a.appendChild(c); }
    }
    decorate(app);
    $$('[data-to]', app).forEach(a => a.addEventListener('click', e => { e.preventDefault(); document.getElementById(a.dataset.to)?.scrollIntoView({ behavior: 'smooth' }); }));
    $$('[data-area]', app).forEach(a => a.addEventListener('click', () => { area = a.dataset.area; query = ''; }));
  }

  // ---------------------------------------------------------------- palette
  const pal = $('#pal'), q = $('#q'), res = $('#res');
  let sel = 0, hits = [];
  function guideHits(qs) {
    const terms = termsOf(qs);
    if (!terms.length) return [];
    const out = [];
    for (const g of D.guides) for (const s of g.sections) {
      const hay = (g.title + ' ' + s.title + ' ' + s.text).toLowerCase();
      if (terms.every(t => hay.includes(t) || (SYN[t] || []).some(x => hay.includes(x)))) {
        const inTitle = terms.filter(t => (g.title + ' ' + s.title).toLowerCase().includes(t)).length;
        out.push({ kind: 'Guide', title: s.id ? `${g.title} › ${s.title}` : g.title, desc: s.text.slice(0, 140), href: '#guide-' + g.slug, to: s.id, s: 8 + inTitle * 6 });
      }
    }
    return out;
  }
  function runPalette() {
    const qs = q.value.trim();
    if (!qs) {
      hits = D.guides.map(g => ({ kind: g.group, title: g.title, desc: g.summary, href: '#guide-' + g.slug, s: 0 }));
    } else {
      const os = searchOptions(qs, '').slice(0, 30).map(r => ({ kind: 'Option · ' + areaOf(r.o.name).name, title: r.o.name, mono: true, desc: (r.o.description || '').split('\n')[0], href: '#' + oid(r.o.name), s: r.s }));
      hits = [...guideHits(qs), ...os].sort((a, b) => b.s - a.s).slice(0, 40);
    }
    sel = 0;
    res.innerHTML = hits.length
      ? hits.map((h, i) => `<li role="option" class="${i ? '' : 'sel'}" style="--i:${Math.min(i, 12)}"><a href="${h.href}" data-i="${i}"><span class="k">${esc(h.kind)}</span><span class="t${h.mono ? ' mono' : ''}">${mark(h.title, qs)}</span><span class="d">${fmt(h.desc, qs)}</span></a></li>`).join('')
      : `<li class="empty">Nothing found for “${esc(qs)}”.</li>`;
  }
  function openPalette() {
    if (pal.open) return;
    pal.showModal(); q.value = ''; runPalette(); q.focus();
  }
  function choose(i) {
    const h = hits[i]; if (!h) return;
    pal.close();
    if (location.hash === h.href) route(); else location.hash = h.href.slice(1);
    if (h.to) setTimeout(() => document.getElementById(h.to)?.scrollIntoView({ behavior: 'smooth' }), 60);
  }
  q.addEventListener('input', runPalette);
  q.addEventListener('keydown', e => {
    const items = $$('li[role=option]', res);
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      if (!items.length) return;
      items[sel]?.classList.remove('sel');
      sel = (sel + (e.key === 'ArrowDown' ? 1 : -1) + items.length) % items.length;
      items[sel].classList.add('sel'); items[sel].scrollIntoView({ block: 'nearest' });
    } else if (e.key === 'Enter') { e.preventDefault(); choose(sel); }
  });
  res.addEventListener('click', e => { const a = e.target.closest('a[data-i]'); if (a) { e.preventDefault(); choose(+a.dataset.i); } });
  pal.addEventListener('click', e => { if (e.target === pal) pal.close(); });
  $('#sbtn').addEventListener('click', openPalette);
  addEventListener('keydown', e => {
    const typing = /^(INPUT|TEXTAREA|SELECT)$/.test(document.activeElement?.tagName || '');
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); openPalette(); }
    else if (e.key === '/' && !typing) { e.preventDefault(); const oq = $('#oq'); if (oq) oq.focus(); else openPalette(); }
  });

  // ---------------------------------------------------------------- routing
  function route() {
    const h = location.hash.slice(1) || 'home';
    const section = h.startsWith('guide-cli') ? 'cli' : h.startsWith('guide-') ? 'guide' : (h === 'options' || h.startsWith('opt-')) ? 'options' : '';
    $$('nav.top a').forEach(a => a.classList.toggle('on', a.dataset.nav === section));
    if (h === 'options') options();
    else if (h.startsWith('opt-')) options(h);
    else if (h.startsWith('guide-')) guide(h.slice(6));
    else home();
    if (!h.startsWith('opt-')) scrollTo(0, 0);
  }
  addEventListener('hashchange', route);
  $('#built').textContent = `${D.options.length} options · ${D.guides.length} guides${D.built ? ' · built ' + D.built : ''}`;
  route();
}
