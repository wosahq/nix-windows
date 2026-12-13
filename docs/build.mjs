// Builds the docs site's data: renders docs/guide/*.md to HTML and bundles it
// with docs/options.json into docs/site/data.js. No dependencies.
//
//   node docs/build.mjs
//
// The site (docs/site/index.html) then works straight from disk.
import { readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const esc = s => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
const slug = s => s.toLowerCase().replace(/<[^>]+>/g, '').replace(/&[a-z]+;/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

function inline(s) {
  // split out code spans first so nothing inside them is formatted
  return s.split(/(`[^`]+`)/).map(part => {
    if (part.startsWith('`') && part.endsWith('`') && part.length > 1) return `<code>${esc(part.slice(1, -1))}</code>`;
    let t = esc(part);
    t = t.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_, text, href) => {
      const ext = /^https?:/.test(href);
      return `<a href="${href}"${ext ? ' target="_blank" rel="noopener"' : ''}>${text}</a>`;
    });
    t = t.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
    t = t.replace(/(^|[\s(])\*([^*\s][^*]*)\*/g, '$1<em>$2</em>');
    return t;
  }).join('');
}

function render(md) {
  const lines = md.replace(/\r\n/g, '\n').split('\n');
  const out = [];
  const toc = [];
  let i = 0;
  const isBlockStart = l => /^(#{1,3} |```|> |- |\d+\. |\|)/.test(l) || l.trim() === '';
  while (i < lines.length) {
    const l = lines[i];
    if (l.trim() === '') { i++; continue; }
    let m;
    if ((m = l.match(/^```(\w*)/))) {
      const lang = m[1] || 'text';
      const body = [];
      i++;
      while (i < lines.length && !lines[i].startsWith('```')) body.push(lines[i++]);
      i++;
      out.push(`<pre data-lang="${lang}"><code class="lang-${lang}">${esc(body.join('\n'))}</code></pre>`);
      continue;
    }
    if ((m = l.match(/^(#{1,3}) (.*)/))) {
      const level = m[1].length;
      const html = inline(m[2]);
      const id = slug(m[2]);
      if (level > 1) toc.push({ level, id, text: m[2].replace(/`/g, '') });
      out.push(`<h${level} id="${id}">${html}</h${level}>`);
      i++;
      continue;
    }
    if (l.startsWith('|')) {
      const rows = [];
      while (i < lines.length && lines[i].startsWith('|')) rows.push(lines[i++]);
      const cells = r => r.replace(/^\||\|$/g, '').split(/(?<!\\)\|/).map(c => c.trim());
      const head = cells(rows[0]);
      const body = rows.slice(2).map(cells);
      out.push('<div class="scroll"><table><thead><tr>' + head.map(h => `<th>${inline(h)}</th>`).join('') +
        '</tr></thead><tbody>' + body.map(r => '<tr>' + r.map(c => `<td>${inline(c)}</td>`).join('') + '</tr>').join('') +
        '</tbody></table></div>');
      continue;
    }
    if (l.startsWith('> ')) {
      const body = [];
      while (i < lines.length && lines[i].startsWith('>')) body.push(lines[i++].replace(/^> ?/, ''));
      out.push(`<aside class="note">${inline(body.join(' '))}</aside>`);
      continue;
    }
    if (/^(- |\d+\. )/.test(l)) {
      const ordered = /^\d+\. /.test(l);
      const items = [];
      while (i < lines.length && (/^(- |\d+\. )/.test(lines[i]) || (/^ {2,}\S/.test(lines[i]) && items.length))) {
        if (/^(- |\d+\. )/.test(lines[i])) items.push(lines[i].replace(/^(- |\d+\. )/, ''));
        else items[items.length - 1] += ' ' + lines[i].trim();
        i++;
      }
      const tag = ordered ? 'ol' : 'ul';
      out.push(`<${tag}>` + items.map(x => `<li>${inline(x)}</li>`).join('') + `</${tag}>`);
      continue;
    }
    const para = [];
    while (i < lines.length && !isBlockStart(lines[i])) para.push(lines[i++]);
    if (!para.length) para.push(lines[i++]);
    out.push(`<p>${inline(para.join(' '))}</p>`);
  }
  return { html: out.join('\n'), toc };
}

// plain text of the guide, for search
const plain = html => html.replace(/<pre[\s\S]*?<\/pre>/g, ' ').replace(/<[^>]+>/g, ' ').replace(/&[a-z]+;/g, ' ').replace(/\s+/g, ' ').trim();

const guideDir = join(here, 'guide');
const guides = readdirSync(guideDir).filter(f => f.endsWith('.md')).sort().map(file => {
  const src = readFileSync(join(guideDir, file), 'utf8').replace(/^﻿/, '');
  const fm = src.match(/^---\r?\n([\s\S]*?)\r?\n---\r?\n/);
  const meta = {};
  if (fm) for (const line of fm[1].split(/\r?\n/)) { const [k, ...v] = line.split(':'); meta[k.trim()] = v.join(':').trim(); }
  const body = fm ? src.slice(fm[0].length) : src;
  const { html, toc } = render(body);
  const sections = [];
  // split text by h2 for section-level search hits
  for (const part of html.split(/(?=<h2 )/)) {
    const h = part.match(/^<h2 id="([^"]+)">([\s\S]*?)<\/h2>/);
    sections.push({ id: h ? h[1] : '', title: h ? plain(h[2]) : meta.title, text: plain(part).slice(0, 600) });
  }
  return {
    slug: file.replace(/^\d+[a-z]?-/, '').replace(/\.md$/, ''),
    title: meta.title || file,
    group: meta.group || 'Guide',
    summary: meta.summary || '',
    html,
    toc,
    sections,
  };
});

const options = JSON.parse(readFileSync(join(here, 'options.json'), 'utf8').replace(/^﻿/, ''));
const data = { built: new Date().toISOString().slice(0, 10), guides, options };
writeFileSync(join(here, 'site', 'data.js'), '// Generated by docs/build.mjs; do not edit.\nwindow.NW_DOCS = ' + JSON.stringify(data) + ';\n');
console.log(`docs/site/data.js: ${guides.length} guides, ${options.length} options`);
