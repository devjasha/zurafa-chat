// An agent pane's conversation, laid out like the Swift package's ChatView. All text goes in as text, never as HTML.
// Load chat-model.js first. The app calls ZurafaChat.setup once, then gives each chat a host (see README).
(function (root) {
  const M = root.ChatModel;
  const el = (tag, cls, text) => { const e = document.createElement(tag); if (cls) e.className = cls; if (text !== undefined) e.textContent = text; return e; };
  const add = (e, ...kids) => { e.append(...kids.filter((k) => k !== null && k !== undefined && k !== false && k !== 0)); return e; };
  /** What the app gives every chat: its icons and popovers, an agent's name, and copying, opening and a folder's git branch. */
  const app = { icon: null, glyph: null, spinner: null, tool: null, pop: null, popRow: null, title: (agent) => agent, branch: async () => null, models: async () => null, copy() {}, open() {} };
const Catalog = {
  claude: [['claude-opus-5-5', 'Opus 5.5'], ['claude-sonnet-5-5', 'Sonnet 5.5'], ['claude-haiku-5-5', 'Haiku 5.5'], ['claude-fable-5-1', 'Fable 5.1']],
  efforts: { claude: ['low', 'medium', 'high', 'xhigh', 'max'], codex: ['low', 'medium', 'high', 'xhigh', 'max'], pi: ['off', 'minimal', 'low', 'medium', 'high', 'xhigh'] },
  modes: [['manual', 'Supervised', 'lock', 'Ask before commands and file changes.'], ['acceptEdits', 'Auto-accept edits', 'pencil', 'Auto-approve edits, ask before other actions.'],
    ['auto', 'Auto', 'spark', 'The agent decides what needs your approval.'], ['bypassPermissions', 'Full access', 'shield', 'Allow commands and edits without asking.'], ['plan', 'Plan mode', 'pencil', 'Review a plan before building.']],
};
const cap = (s) => s && s[0].toUpperCase() + s.slice(1);

/** Markdown as elements, by the Mac's MarkdownBlock.parse: headings, rules, pipe tables, quotes, nested lists, code
 * fences, and inline code, bold, italic, strike and web links. Web only: column alignment, "\|" in cells, task boxes;
 * a paragraph's lines break where the Mac joins them. */
function markdown(text) {
  const out = el('div', 'md'), lines = text.split('\n');
  const inline = (into, s) => {
    if (s.length > 4000) return into.append(s); // A very long line stays text: no pattern runs over it.
    // A link's text holds no "[" and is at most 300 long, so a line of "[" isn't quadratic.
    const re = /`([^`]+)`|\*\*([^*]+)\*\*|~~([^~]+)~~|(?<![\w*])\*([^*\s][^*]*)\*(?!\w)|(?<!\w)_([^_\s][^_]*)_(?!\w)|\[([^\]\[\n]{1,300})\]\((https?:\/\/[^\s)]+)\)|(https?:\/\/[^\s)<>\]]+)/g;
    let at = 0;
    for (let m; (m = re.exec(s));) {
      let e;
      if (m[1]) e = el('code', '', m[1]);
      else if (m[2]) { e = el('b'); inline(e, m[2]); }
      else if (m[3]) { e = el('s'); inline(e, m[3]); }
      else if (m[4] || m[5]) { e = el('i'); inline(e, m[4] || m[5]); }
      else {
        const url = m[7] || m[8].replace(/[.,:;!?'"]+$/, ''); // A bare link ends before the sentence's punctuation.
        if (m[8]) re.lastIndex = m.index + url.length;
        e = el('a', '', m[6] || url); e.href = '#'; e.title = url; e.onclick = (x) => { x.preventDefault(); app.open(url); };
      }
      into.append(s.slice(at, m.index), e); at = re.lastIndex;
    }
    into.append(s.slice(at));
  };
  const cells = (r) => r.trim().replace(/^\|/, '').replace(/\|$/, '').split(/(?<!\\)\|/).map((c) => c.trim().replace(/\\\|/g, '|'));
  // As the Mac: a separator starts with "|" and holds only "|-: ".
  const isSep = (r) => { const t = (r || '').trim(); return t.length <= 1000 && /^\|[|\-: ]*$/.test(t) && t.includes('-'); };
  let para = null;
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i], t = l.trim();
    const fence = l.length <= 4000 && /^(```|~~~)\s*(\S*)/.exec(t);
    if (l.length > 4000) { out.append(el('p', '', l)); para = null; }
    else if (fence) {
      const code = [];
      while (++i < lines.length && !lines[i].trim().startsWith(fence[1])) code.push(lines[i]);
      const pre = el('pre'); if (fence[2]) pre.dataset.lang = fence[2]; pre.append(el('code', '', code.join('\n'))); out.append(pre); para = null;
    } else if (!t) para = null;
    else if (/^#{1,6}\s/.test(t)) { const n = t.match(/^#+/)[0].length, h = el(`h${Math.min(n + 2, 6)}`, `h${n}`); inline(h, t.slice(n).trim()); out.append(h); para = null; }
    else if (/^([-*_])\1{2,}$/.test(t.replace(/\s/g, ''))) { out.append(el('hr')); para = null; }
    else if (t.startsWith('|') && isSep(lines[i + 1])) {
      // As the Mac: every row starts with "|", and the table ends at the first line that doesn't.
      const head = cells(t).slice(0, 50), align = cells(lines[i + 1]).map((c) => (c.startsWith(':') && c.endsWith(':') ? 'center' : c.endsWith(':') ? 'right' : c.startsWith(':') ? 'left' : ''));
      const td = (tag, c, k) => { const e = el(tag); e.style.textAlign = align[k] || ''; inline(e, c); return e; };
      const body = el('tbody'); let rows = 0;
      for (i++; i + 1 < lines.length && lines[i + 1].trim().startsWith('|'); i++, rows++) {
        if (rows < 500) body.append(add(el('tr'), ...cells(lines[i + 1]).slice(0, head.length).map((c, k) => td('td', c, k))));
      }
      out.append(add(el('div', 'table'), add(el('table'), add(el('thead'), add(el('tr'), ...head.map((c, k) => td('th', c, k)))), body)));
      if (rows > 500) out.append(el('p', 'more', `… ${rows - 500} more rows`));
      para = null;
    } else if (t.startsWith('>')) {
      const q = [t.replace(/^>\s?/, '')]; while (i + 1 < lines.length && lines[i + 1].trim().startsWith('>')) q.push(lines[++i].trim().replace(/^>\s?/, ''));
      const bq = el('blockquote'); inline(bq, q.join(' ')); out.append(bq); para = null;
    } else if (/^\s*(?:[-*+]|\d+[.)])\s+/.test(l)) {
      // Nested by indent (2 spaces a level), numbered lists keep their start, "- [ ]" / "- [x]" get boxes.
      const stack = [];
      for (; i < lines.length; i++) {
        const m = lines[i].length <= 4000 && /^(\s*)(?:([-*+])|(\d+)[.)])\s+(.*)/.exec(lines[i]);
        if (!m) { if (/^\s+\S/.test(lines[i]) && lines[i].length <= 4000) { const li = stack.at(-1).list.lastChild; li.append(' '); inline(li, lines[i].trim()); continue; } i--; break; }
        const depth = Math.floor(m[1].replace(/\t/g, '  ').length / 2), tag = m[2] ? 'UL' : 'OL';
        while (stack.length && stack.at(-1).depth > depth) stack.pop();
        if (!stack.length || stack.at(-1).depth < depth || stack.at(-1).list.tagName !== tag) {
          if (stack.length && stack.at(-1).depth === depth) stack.pop();
          const list = el(tag); if (tag === 'OL' && m[3] !== '1') list.start = +m[3];
          (stack.length ? stack.at(-1).list.lastChild || out : out).append(list); stack.push({ depth, list });
        }
        const li = el('li'), task = /^\[([ xX])\]\s+(.*)/.exec(m[4]);
        if (task) { li.className = 'task'; li.append(el('span', `box${task[1] === ' ' ? '' : ' on'}`, task[1] === ' ' ? '' : '✓')); inline(li, task[2]); } else inline(li, m[4]);
        stack.at(-1).list.append(li);
      }
      para = null;
    } else if (para) { para.append(el('br')); inline(para, t); } else { out.append(para = el('p')); inline(para, t); }
  }
  return out;
}

/** The chat's timing in ms, as the Mac's ChatMotion; chat.css has the same curve (--ease) and durations. One thing moves at a
 * time: the work above folds away, then the answer is revealed block by block (M.plan at `speed`, a line being `line` px). */
const motion = { ease: 'cubic-bezier(0.2, 0.8, 0.2, 1)', fold: 200, step: 150, user: 200, speed: 1.8, line: 19 };
/** What just came in animates in (chat.css `cls`) from its arrival, so a redraw carries on where it was instead of starting
 * over. Nothing for history (no `arrived`), nor with Reduce Motion: no delay either. */
function appear(e, item, cls, ms, delay = 0) {
  const gone = Date.now() - item?.arrived;
  if (item?.arrived && !still() && gone < delay + ms) { e.classList.add(cls); e.style.animationDelay = `${delay - gone}ms`; }
  return e;
}
// The action bar's icons, as in the mockup (16 px grid, stroked).
const ICONS = { copy: [['rect', { x: 5, y: 5, width: 8.5, height: 8.5, rx: 2 }], ['path', { d: 'M3 10.5V4a1.5 1.5 0 0 1 1.5-1.5H10' }]],
  up: [['path', { d: 'M5 7v6.5H3V7zM5 7l2.5-4.5c1 0 1.8.8 1.6 1.8L8.7 6.5h3.6a1.3 1.3 0 0 1 1.3 1.5l-.8 4.3a1.5 1.5 0 0 1-1.5 1.2H5' }]],
  reply: [['path', { d: 'M6.5 4 2.5 8l4 4M2.5 8h7a4 4 0 0 1 4 4v1' }]] };
function mark(name) {
  const ns = 'http://www.w3.org/2000/svg', svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('viewBox', '0 0 16 16'); svg.setAttribute('aria-hidden', 'true');
  for (const [tag, attrs] of ICONS[name]) { const e = document.createElementNS(ns, tag); for (const k in attrs) e.setAttribute(k, attrs[k]); svg.append(e); }
  return svg;
}

const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches;
// Thumbnails by path and size, kept across redraws (the chat redraws whole): a promise of a data: URL, or null for a paste
// that is gone, with `done` and `value` once it is in, so a redraw shows it at once.
// shortcut: a failure is kept too (a reconnect doesn't retry it); reopen the chat to retry.
const thumbs = new Map();
function thumb(host, path, max) {
  const key = `${max} ${path}`;
  if (thumbs.has(key)) return thumbs.get(key);
  const got = (host.pasteThumb ? host.pasteThumb(path, max) : Promise.reject(new Error('no thumbnails'))).then((r) => `data:${r.mime};base64,${r.data}`, () => null);
  got.then((v) => Object.assign(got, { done: true, value: v }));
  thumbs.set(key, got);
  return got;
}
/** A screenshot whole, over the window, until a click or Escape; the thumbnail shows until the full image is in. */
function lightbox(host, path, small) {
  const box = el('div', 'lightbox'), img = el('img');
  img.alt = 'Screenshot';
  img.src = small;
  box.tabIndex = -1;
  box.append(img);
  const close = () => { box.remove(); removeEventListener('keydown', esc, true); };
  const esc = (e) => { if (e.key === 'Escape') { e.stopPropagation(); close(); } };
  box.onclick = close;
  addEventListener('keydown', esc, true);
  document.body.append(box);
  box.focus();
  thumb(host, path, 0).then((r) => { if (r) img.src = r; });
}
/** Asks the app for an agent's models (Pi's depend on its logins), again after half a minute. */
const modelsRead = {};
function loadModels(agent) {
  if (Date.now() - (modelsRead[agent] || 0) < 30000) return;
  modelsRead[agent] = Date.now();
  app.models(agent).then((list) => { if (list?.length) Catalog[agent] = list; }, () => {});
}

/** The composer's chips. `change` null shows them without letting them change. */
function controls(agent, settings, change, pickAgent) {
  const box = el('div', 'chips'), known = Object.hasOwn(Catalog.efforts, agent);
  const chip = (label, kids, menu) => { const b = el('button', 'chip'); b.type = 'button'; b.title = label; b.setAttribute('aria-label', label); add(b, ...kids); b.onclick = () => app.pop(b, menu(), { up: true, width: 300 }); box.append(b); };
  const menu = (...rows) => add(el('div'), ...rows);
  const group = (t) => el('div', 'group', t), note = !change && el('p', 'group', 'This agent takes these only when it starts: pick them in a new chat.');
  if (pickAgent) chip('Agent', [app.glyph(agent, 14), el('span', '', app.title(agent)), app.icon('chevdown', 9)], () => menu(...Object.keys(Catalog.efforts).map((a) => app.popRow({ title: app.title(a), on: a === agent, check: true, click: () => pickAgent(a) }))));
  if (!known) return box;
  loadModels(agent);
  const models = () => Catalog[agent] || [], name = (id) => models().find((m) => m[0] === id)?.[1] || id.split('/').pop();
  chip('Model and reasoning', [!pickAgent && app.glyph(agent, 14), el('span', '', settings.model ? name(settings.model) : 'Default model'), settings.effort && el('small', '', cap(settings.effort)), app.icon('chevdown', 9)], () => menu(
    models().length && group('Model'), ...models().map(([id, t, provider]) => app.popRow({ title: t, trailing: provider, on: id === settings.model, check: true, disabled: !change, click: () => change({ model: id }) })),
    group('Reasoning'), ...Catalog.efforts[agent].map((e) => app.popRow({ title: cap(e), on: e === settings.effort, check: true, disabled: !change, click: () => change({ effort: e }) })), note));
  if (agent !== 'pi') {
    const now = Catalog.modes.find((m) => m[0] === settings.mode);
    chip('Access', [app.icon(now?.[2] || 'lock', 13), el('span', '', now?.[1] || 'Default access'), app.icon('chevdown', 9)], () => menu(
      ...Catalog.modes.filter((m) => m[0] !== 'plan' || agent === 'claude').map(([id, title, i, detail]) => app.popRow({ name: i, title, detail, on: id === settings.mode, disabled: !change, click: () => change({ mode: id }) })), note));
  }
  return box;
}

/** The message box: Return sends, Shift+Return starts a new line. `send` answers whether it went.
 * `zurs()`: the Zurs it may tag; typing "@" lists them above the text, and a pick completes the word.
 * `face(name)`: a Zur's pixel avatar, which perches on the box's top edge while the text tags it.
 * `attach`: the host's way to attach files (`pick()`, `paths(files)`, `clipboard()`, `remote`: the host they're copied to);
 * with it the box has a + menu, takes pasted and dropped files, and sends each as `@path` before the text. */
function composer(send, zurs = () => [], face = null, attach = null) {
  const form = el('form', 'composer'), text = el('textarea'), row = el('div', 'chips'), chips = el('div'), go = el('button', 'send'), tags = el('div', 'zurtags'), quoteBox = el('div', 'quote');
  text.placeholder = 'Ask, build, / for commands, @ for references…';
  text.setAttribute('aria-label', 'Message the agent');
  go.setAttribute('aria-label', 'Send'); go.title = 'Send (Enter; Shift+Enter for a new line)';
  go.append(app.icon('up', 14, 2));
  go.disabled = true;
  // Attachments: done (`path`), failed (`error`) or still copying (`copying`); Send waits for the copies.
  let items = [], busy = 0;
  const strip = el('div', 'strip');
  const where = () => (attach.remote ? `Copying to ${attach.remote}…` : 'Attaching…');
  const drawStrip = () => {
    strip.replaceChildren(...items.map((i) => {
      const x = el('button', 'unattach'); x.type = 'button'; x.title = `Remove ${i.name || 'this'}`; x.setAttribute('aria-label', x.title); x.append(app.icon('x', 8, 2));
      x.onclick = () => { items = items.filter((j) => j !== i); drawStrip(); text.focus(); };
      if (i.copying) return add(el('span', 'file'), el('span', 'ring'), el('b', '', i.name), el('small', '', where()));
      if (i.error) return add(el('span', 'file err'), app.icon('warn', 12), el('span', '', i.error), x);
      if (i.thumb) { const t = el('span', 'thumb'), img = el('img'); img.src = i.thumb; img.alt = i.name; t.title = i.name; return add(t, img, x); }
      const f = add(el('span', 'file'), app.icon('file', 13), el('b', '', i.name), el('small', '', M.fileSize(i.size)), x); f.title = i.path; return f;
    }));
    strip.hidden = !items.length;
    size();
  };
  /** Shows `names` copying until `job` gives the files back (a pick names none: it shows them when done). */
  const take = async (job, names = []) => {
    const copying = names.map((name) => ({ name, copying: true }));
    items = [...items, ...copying];
    busy++; drawStrip();
    let got;
    try { got = await job; } catch (e) { got = [{ error: e.message }]; }
    busy--;
    items = M.attachAdd(items.filter((i) => !copying.includes(i)), got || []);
    drawStrip();
  };
  if (attach) {
    const pick = () => take(attach.pick()), paste = () => take(attach.clipboard(), ['Pasted image']);
    const plus = el('button', 'chip attachbtn'); plus.type = 'button'; plus.title = 'Attach'; plus.setAttribute('aria-label', 'Attach'); plus.append(app.icon('plus', 13, 2));
    plus.onclick = () => app.pop(plus, add(el('div'),
      app.popRow({ name: 'file', title: 'Upload file', detail: attach.remote ? `Files or images, copied to ${attach.remote}` : 'Files or images', trailing: 'Ctrl+U', click: pick }),
      app.popRow({ name: 'image', title: 'Paste image', detail: 'The image on the clipboard', trailing: 'Ctrl+V', click: paste })), { up: true, width: 300 });
    row.append(plus);
    text.addEventListener('keydown', (e) => { if ((e.ctrlKey || e.metaKey) && !e.altKey && !e.shiftKey && e.key.toLowerCase() === 'u') { e.preventDefault(); pick(); } });
    // Files copied in Explorer come with paths; a screenshot is an image alone, read by the app from the clipboard.
    text.onpaste = (e) => {
      const files = [...(e.clipboardData?.files || [])];
      if (!files.length && ![...(e.clipboardData?.types || [])].some((t) => t.startsWith('image/'))) return;
      e.preventDefault();
      const image = files.length && files.every((f) => f.type.startsWith('image/'));
      take(attach.paths(files).then((got) => (got.length || !image ? got : attach.clipboard())), files.length ? files.map((f) => f.name) : ['Pasted image']);
    };
  }
  // The answer a reply quotes (`{ name, time, snippet }`): a chip over the text, sent as a quote ahead of it.
  let quote = null;
  const reply = (q) => {
    quote = q;
    quoteBox.hidden = !q;
    if (!q) return quoteBox.replaceChildren();
    const x = el('button', 'x', '✕'); x.type = 'button'; x.title = 'Don’t reply to it'; x.setAttribute('aria-label', x.title);
    x.onclick = () => { reply(null); text.focus(); };
    quoteBox.replaceChildren(el('i'), el('b', '', `${q.name} ${q.time}`), el('span', '', q.snippet), x);
    text.focus();
  };
  reply(null);
  const message = () => (quote && text.value.trim() ? M.replyQuote(quote.time, quote.snippet) + text.value.trim() : text.value);
  row.append(chips, el('span', 'grow'), go);
  form.append(tags, quoteBox, strip, text, row);
  /** Lets files dropped anywhere on `box` attach, with an overlay while they're dragged over it. */
  const dropOn = (box) => {
    if (!attach) return;
    const over = el('div', 'dropover');
    const files = (e) => [...(e.dataTransfer?.types || [])].includes('Files');
    box.addEventListener('dragover', (e) => {
      if (!files(e)) return;
      e.preventDefault();
      e.dataTransfer.dropEffect = 'copy';
      if (over.isConnected) return;
      over.replaceChildren(add(el('div'), el('b', '', attach.remote ? `Drop to copy to ${attach.remote}` : 'Drop to attach'), el('small', '', 'up to 10 files, 11 MB each')));
      box.append(over);
    });
    box.addEventListener('dragleave', (e) => { if (!box.contains(e.relatedTarget)) over.remove(); });
    box.addEventListener('drop', (e) => {
      over.remove();
      if (!files(e)) return;
      e.preventDefault();
      const dropped = [...e.dataTransfer.files];
      take(attach.paths(dropped), dropped.map((f) => f.name));
    });
  };
  const suggest = () => {
    const word = /(?:^|\s)@(\S*)$/.exec(text.value)?.[1];
    const names = word === undefined ? [] : zurs().filter((z) => z.startsWith(word)).sort();
    tags.replaceChildren(...names.map((z) => {
      const b = el('button', 'zurtag', `@${z}`);
      b.type = 'button';
      b.title = 'Zur: the chat joins its crew';
      b.onclick = () => { text.value = text.value.replace(/@\S*$/, `@${z} `); suggest(); text.focus(); };
      return b;
    }));
    tags.hidden = !names.length;
    perch(face && M.zurTag(text.value, zurs())?.zur);
  };
  // The tagged Zur slides in along the top edge and hops; another tag replays it, no tag hops it off.
  let perched = null;
  const perch = (name) => {
    if ((perched?.dataset.zur || null) === (name || null)) return;
    if (perched) { const gone = perched; gone.classList.add('off'); setTimeout(() => gone.remove(), 220); }
    perched = name ? add(el('div', 'perch'), face(name)) : null;
    if (perched) { perched.dataset.zur = name; perched.title = name; form.append(perched); }
  };
  const size = () => { go.disabled = busy > 0 || !M.attachText(items, text.value); text.style.height = 'auto'; text.style.height = `${text.scrollHeight}px`; suggest(); };
  text.oninput = size;
  text.onkeydown = (e) => { if (e.key === 'Enter' && !e.shiftKey && !e.altKey && !e.isComposing) { e.preventDefault(); form.requestSubmit(); } };
  form.onsubmit = async (e) => {
    e.preventDefault();
    const t = M.attachText(items, message());
    if (!t || form.busy || busy) return;
    form.busy = go.disabled = true;
    if (await send(t)) { text.value = ''; items = []; reply(null); drawStrip(); }
    form.busy = false;
    size();
  };
  drawStrip();
  return { form, text, setChips: (c) => chips.replaceChildren(c), dropOn, reply };
}
async function footer(box, path, { live, usage = {}, extra } = {}) {
  const part = (...kids) => add(el('span'), ...kids);
  const meter = (t, v) => { const p = el('progress'); p.max = 1; p.value = v; p.setAttribute('aria-label', t); return part(el('span', '', t), p, el('span', '', `${Math.round(Math.min(Math.max(v, 0), 1) * 100)}%`)); };
  const kids = (branch) => [extra || part(app.icon('folder', 13), el('span', '', (path || '~').split(/[\\/]/).filter(Boolean).pop() || path || '~')), branch && part(app.icon('branch', 13), el('span', '', branch)), el('span', 'grow'),
    usage.limit !== undefined && meter(`${usage.hours ? `${usage.hours}h` : 'Plan'} usage`, usage.limit), usage.context !== undefined && meter('Context', usage.context), live && app.spinner(12)].filter(Boolean);
  const turn = box.turn = (box.turn || 0) + 1;
  box.replaceChildren(...kids(box.branch?.path === path ? box.branch.name : null));
  const name = path ? await app.branch(path) : null;
  if (box.turn !== turn) return; // drawn again meanwhile
  box.branch = { path, name };
  box.replaceChildren(...kids(name));
}

class Chat {
  constructor(host, key) {
    Object.assign(this, { host, key, playing: [], data: M.newChat(), open: new Map(), pages: 1, changed: {}, answered: new Set(), box: el('div', 'chat'), log: el('div', 'log'), ask: el('div'), under: el('div', 'under') });
    this.col = this.log.appendChild(el('div', 'col'));
    this.input = composer(async (t) => {
      // "@NAME" of a Zur puts this chat in its crew; the rest goes to the agent.
      const tag = this.host.joinZur && M.zurTag(t, this.host.zurs?.() || []);
      if (tag) {
        const failed = await this.host.joinZur(tag.zur);
        if (failed) { this.problem = failed; this.drawUnder(); return false; }
        if (!tag.text) return true;
        t = tag.text;
      }
      const problem = await this.host.type(t);
      if (problem) { this.problem = problem; this.drawUnder(); return false; }
      this.problem = null;
      if (this.data.statusOnly) { this.data.items.push({ id: `sent-${Date.now()}`, kind: 'user', text: t, ok: true }); }
      this.draw(true);
      return true;
    }, () => (this.host.joinZur && this.host.zurs?.()) || [], this.host.zurFace, this.host.attach);
    // Ctrl/Cmd+Shift+Y in the chat: the keyboard to the approval card. The message box itself never answers.
    this.box.addEventListener('keydown', (e) => {
      if (!((e.ctrlKey || e.metaKey) && e.shiftKey && !e.altKey && e.key.toLowerCase() === 'y')) return;
      const p = this.permission();
      if (!p?.options.length) return;
      e.preventDefault();
      e.stopPropagation(); // not the app's own Ctrl+Shift+Y as well
      this.armedPrompt = p.prompt;
      this.drawAsk(true);
    });
    // The keyboard left the card (a click into the message box, say): the card answers no keys any more.
    this.ask.addEventListener('focusout', (e) => {
      if (this.redrawing || !this.armedPrompt || this.ask.contains(e.relatedTarget)) return;
      this.armedPrompt = null;
      this.drawAsk();
    });
    // An answer that came in while the reader was scrolled up: a click goes down to it; reaching the bottom clears it.
    this.pill = el('button', 'pill', 'New answer ↓');
    this.pill.hidden = true;
    this.pill.onclick = () => { this.pill.hidden = true; this.log.scrollTo({ top: this.log.scrollHeight, behavior: still() ? 'auto' : 'smooth' }); };
    // Scrolling away mid-reveal shows the answer whole at once.
    this.log.addEventListener('scroll', () => { this.stuck = this.atBottom(); if (this.stuck) this.pill.hidden = true; else this.finish(); });
    // What grows or shrinks after a draw (a picture loading, the composer growing, the chat shown again) keeps a chat
    // that was at its bottom there; a reader scrolled up stays where they are.
    this.sizes = new ResizeObserver(() => { if (this.stuck) this.log.scrollTop = this.log.scrollHeight; });
    this.sizes.observe(this.col);
    this.sizes.observe(this.log);
    this.box.append(this.log, add(el('div', 'col bottom'), this.pill, this.ask, this.input.form, this.under));
    this.input.dropOn(this.box);
    this.box.lastChild.style.paddingBottom = '10px';
    this.read();
    this.clock = setInterval(() => this.tick(), 1000);
  }
  get meta() { return this.host.meta(); }
  get live() { return ['working', 'blocked'].includes(this.meta.state); }
  /** The last turn's live: past the agent's own, until its answer is read (or 2 s), so the typing bubble keeps its place. */
  get held() { return M.liveForChat(this.data.items, this.live, this.ended); }
  atBottom() { const log = this.log; return log.scrollHeight - log.scrollTop - log.clientHeight < 40; }
  close() { this.closed = true; cancelAnimationFrame(this.frame); this.sizes.disconnect(); clearTimeout(this.poll); clearTimeout(this.hold); clearInterval(this.clock); this.box.remove(); }
  async read() {
    clearTimeout(this.poll);
    if (this.reading) { this.again = true; return; }
    this.reading = true;
    try {
      const r = await this.host.read(this.data.from);
      if (this.closed) return;
      // What joins a chat already shown arrived live and streams in; the first read, or one starting over, is history.
      for (const i of M.read(this.data, r)) i.arrived = Date.now();
      if (r.lines.length) this.newAt = Date.now();
      const changed = r.lines.length || this.failed || !this.drawn;
      this.failed = null;
      if (changed) this.draw();
    } catch (e) { if (this.closed) return; if (this.failed !== e.message) { this.failed = e.message; this.draw(); } } finally { this.reading = false; }
    if (this.closed) return;
    if (this.again) { this.again = false; this.read(); return; }
    // shortcut: polls while the chat shows, as the Mac does for remote panes; have the daemon push lines if this lags.
    // 300 ms while the agent is on it and the window is in front; 1 s otherwise, and once 2 min passed without new lines.
    const fast = this.held && !document.hidden && document.hasFocus() && Date.now() - (this.newAt || 0) < 120000;
    this.poll = setTimeout(() => this.read(), fast ? 300 : 1000);
  }
  /** Reads the host's older lines into the chat and shows a page more. */
  async earlier() {
    if (this.paging) return;
    this.paging = true;
    try {
      const all = await this.host.earlier?.();
      if (this.closed) return;
      if (all) this.data = M.rebuild(this.data, all);
      this.page();
    } catch { /* the button stays, to try again */ } finally { this.paging = false; }
  }
  /** A page more of older turns, above what the reader looks at, which stays put. */
  page() {
    const log = this.log, height = log.scrollHeight, at = log.scrollTop;
    this.pages++;
    this.draw();
    log.scrollTop = at + log.scrollHeight - height;
  }
  /** Redraws when the pane's own state changed. */
  update() {
    const m = this.meta, now = JSON.stringify([m.state, m.record?.msg, m.agentName, m.path, m.permission]);
    if (this.was === now) return;
    this.was = now;
    if (this.state !== undefined && this.state !== m.state) {
      // It stopped: the last turn stays live until the answer is read, which happens now, or for 2 s at most.
      this.ended = this.live ? undefined : Date.now();
      clearTimeout(this.hold);
      if (this.ended) this.hold = setTimeout(() => { if (this.drawn) this.draw(); }, 2050);
      this.newAt = Date.now();
      this.read();
    }
    this.state = m.state;
    if (this.drawn) this.draw();
  }
  tick() { const t = this.log.querySelector('.clock'); if (t?.start) t.textContent = `${this.meta.agentName} working for ${M.duration(Date.now() - t.start)}`; }
  draw(down) {
    const log = this.log, end = down || !this.drawn || this.atBottom(), at = log.scrollTop;
    this.drawn = true;
    // The live line and the work above it, as they were: when the answer takes its place, the work folds away first.
    const typing = this.col.querySelector('.body.typing'), was = typing && { id: typing.dataset.turn, work: typing.parentNode.querySelector(':scope > .work') };
    const turns = M.turns(this.data.items, this.held, this.data.tokens), from = Math.max(0, turns.length - 30 * this.pages);
    // The agent's colour (line, dot, 👍, quotes): the host's (a Zur's or the program's), else its Zur's, else the ink.
    const color = this.host.color?.() || this.host.noteZur?.(this.meta.agentName)?.color;
    if (color) this.box.style.setProperty('--c', color); else this.box.style.removeProperty('--c');
    this.playing = [];
    this.folding = !!was?.work;
    const more = (from > 0 || this.host.hasEarlier?.()) && el('button', 'btn', 'Show earlier messages');
    if (more) more.onclick = () => (from > 0 ? this.page() : this.earlier());
    this.col.replaceChildren();
    add(this.col, more, ...turns.slice(from).map((t, i) => this.turn(t, from + i === turns.length - 1)));
    if (!turns.length) this.col.append(this.empty());
    if (end) log.scrollTop = log.scrollHeight; else log.scrollTop = at;
    // Out of the page every chat measures as at its bottom: it keeps what it was.
    if (log.isConnected) this.stuck = end;
    const answer = turns.at(-1)?.answer;
    if (answer?.arrived && answer.id !== this.lastAnswer && !end) this.pill.hidden = false;
    this.lastAnswer = answer?.id;
    if (was) this.morph(was, end);
    this.play();
    this.drawAsk();
    this.drawUnder();
    const s = { ...this.data.settings, ...this.changed };
    this.input.setChips(controls(this.meta.agent, s, this.meta.agent === 'claude' ? (c) => this.change(c) : null));
  }
  /** The answer took the live line's place: the work above folds away (its reveal starts after, see turn()); a chat at the
   * bottom keeps its bottom still. Web animations leave no height behind, even when cut short. */
  morph(was, end) {
    const a = [...this.col.querySelectorAll('.body')].find((x) => x.dataset.turn === was.id);
    if (!a || a.classList.contains('typing') || still()) return;
    const fold = a.parentNode.querySelector(':scope > .fold');
    if (was.work && fold && !a.parentNode.querySelector(':scope > .work')) {
      was.work.inert = true;
      fold.after(was.work);
      // Held at nothing once done and taken out then, or on a timer where a hidden window sends no finish.
      const gone = () => was.work.remove();
      was.work.animate([{ height: `${was.work.offsetHeight}px`, opacity: 1, overflow: 'hidden' }, { height: '0px', opacity: 0, overflow: 'hidden' }],
        { duration: motion.fold, easing: motion.ease, fill: 'forwards' }).onfinish = gone;
      setTimeout(gone, motion.fold + 50);
    }
    if (!end) return;
    this.until = performance.now() + motion.fold + 10;
    this.keep();
  }
  /** Holds a chat that was at the bottom there, frame by frame, while an answer grows in and the work above it folds. */
  keep() {
    this.log.scrollTop = this.log.scrollHeight;
    if (performance.now() < this.until) requestAnimationFrame(() => this.keep());
  }
  async change(c) {
    const before = this.changed;
    this.changed = { ...before, ...c };
    this.problem = null;
    this.draw();
    try { await this.host.change(c); } catch { this.changed = before; this.problem = 'Could not change that in this session'; this.draw(); }
  }
  empty() {
    const n = el('div', 'none'), live = this.live && !this.failed;
    n.append(el('b', '', this.failed ? 'Chat unavailable' : live ? `${this.meta.agentName} is working…` : 'No messages to show'));
    n.append(el('span', '', this.failed || (this.data.statusOnly ? "Zurafa can't read this agent's conversation. Only answers it reports show here; the terminal has everything." : 'Send a message below to begin.')));
    const b = el('button', 'btn', 'Show Terminal');
    b.onclick = () => this.host.showTerminal();
    n.append(b);
    return n;
  }
  toggle(id, fallback) { this.open.set(id, !(this.open.get(id) ?? fallback)); this.draw(); }
  turn(t, last) {
    const m = this.meta, live = last && this.held, box = el('div', 'turn');
    // Notes from other agents are steps of the fold below (M.foldSteps); blocked and error notes stay lines of their own.
    if (t.notes) box.append(...t.notes.flatMap((n, i) => { if (M.inFold(n)) return []; const b = this.user(n, `n:${t.id}:${i}`, t.user?.at); return [n.kind === 'user' ? appear(b, t.user, 'rise', motion.user) : b]; }));
    const time = (x) => (x ? Date.parse(x) : NaN), start = time(t.user?.at || t.work[0]?.at), steps = M.foldSteps(t);
    const end = Math.max(...[...t.work, t.answer].filter(Boolean).map((i) => time(i.end || i.at)).filter((x) => x)), took = end > start ? M.duration(end - start) : null;
    // B3: the fold line is the message's head; the answer sits under it, 22 px in, with a line in the agent's colour that ends in a dot.
    if (live || steps.length || t.answer) {
      const msg = el('div', 'msg'), shown = this.open.get(t.id) ?? live, f = el('button', `fold${shown && steps.length ? ' open' : ''}`), mk = el('span', 'mk');
      const mark = live ? app.icon('spark', 14) : app.glyph(m.program, 13);
      if (live) mark.setAttribute('class', `star${m.state === 'blocked' ? ' wait' : ''}`);
      const chv = app.icon('chev', 10, 2); chv.setAttribute('class', 'chv');
      add(mk, mark, steps.length && chv);
      const title = M.foldTitle(t, m.agentName, took), badge = M.joinedLabel(t);
      const text = live ? (m.state === 'blocked' ? m.record?.msg || 'Waiting for you' : start ? `${m.agentName} working for ${M.duration(Date.now() - start)}` : `${m.agentName} working…`) : title.head;
      const label = el('span', live ? 'shimmer' : '');
      if (!live && text.startsWith(m.agentName)) add(label, el('b', '', m.agentName), text.slice(m.agentName.length)); else label.textContent = text;
      if (live && m.state !== 'blocked' && start) { label.classList.add('clock'); label.start = start; }
      f.append(mk, label);
      if (!live && title.from) f.append(add(el('span', 'nf'), this.host.noteZur?.(title.from)?.face || title.from[0].toUpperCase()), el('span', '', title.from + title.tail));
      if (!live && badge) f.append(el('span', 'badge', badge));
      f.disabled = !steps.length;
      f.setAttribute('aria-expanded', shown);
      f.onclick = () => this.toggle(t.id, live);
      msg.append(f);
      if (shown && steps.length) msg.append(add(el('div', 'work'), ...steps.map((s) => (s.note ? this.noteStep(s) : this.step(s, live)))));
      if (t.answer) msg.append(this.answerBody(t, took));
      else if (live) msg.append(this.liveLine(t));
      box.append(msg);
    }
    const files = new Map();
    for (const i of t.work) if (i.ok) for (const e of i.edits || []) { const c = M.counts([e]), f = files.get(e.path) || { added: 0, removed: 0 }; files.set(e.path, { added: f.added + c.added, removed: f.removed + c.removed }); }
    if (files.size) {
      const list = el('div', 'files'), sum = [...files.values()].reduce((a, b) => ({ added: a.added + b.added, removed: a.removed + b.removed }));
      list.append(add(el('div'), el('small', '', files.size === 1 ? '1 file changed' : `${files.size} files changed`), ...this.counts(sum)));
      for (const [p, c] of files) { const n = el('span', 't', m.path && p.startsWith(m.path) ? p.slice(m.path.length + 1) : p); n.title = p; list.append(add(el('div'), app.icon('file', 12), n, ...this.counts(c))); }
      box.append(list);
    }
    return box;
  }
  /** An answer: its Markdown, laid out once, and the action bar. One that just arrived is revealed block by block (play()),
   *  timed from when it first showed as the answer, so a redraw carries on where it was. */
  answerBody(t, took) {
    const a = t.answer, body = el('div', 'body'), ln = el('span', 'ln'), dot = el('span', 'dot'), md = markdown(a.text || '');
    body.dataset.turn = t.id;
    body.answerText = a.text || '';
    add(body, ln, dot, md, this.actions(t, took));
    if (a.arrived && !a.from) a.from = Date.now() + (this.folding ? motion.fold : 0); // after the work above folded away
    if (a.arrived && !a.shown) { body.classList.add('playing'); this.playing.push({ item: a, body, md, ln, dot }); }
    return body;
  }
  /** Copy, 👍 (local, kept in localStorage), Reply (a quote chip in the composer) and the turn's tokens with their tooltip. */
  actions(t, took) {
    const a = t.answer, bar = el('div', 'abar'), m = this.meta;
    const button = (label, icon, words, click) => { const b = add(el('button', 'b'), mark(icon), words && el('span', '', words)); b.type = 'button'; b.title = label; b.setAttribute('aria-label', label); b.onclick = click; return b; };
    const up = button('Thumbs up', 'up', '', () => { const on = M.react(a.id, '👍') === '👍'; up.classList.toggle('on', on); up.setAttribute('aria-pressed', on); });
    const on = M.reactions()[a.id] === '👍';
    up.classList.toggle('on', on); up.setAttribute('aria-pressed', on);
    add(bar, button('Copy the answer', 'copy', 'Copy', () => {
      app.copy(a.text || '');
      bar.querySelector('.copied')?.remove();
      const toast = bar.appendChild(el('div', 'copied', 'Copied'));
      setTimeout(() => toast.remove(), 1200);
    }), up, button('Reply to this answer', 'reply', 'Reply', () => this.input.reply({ name: m.agentName, time: M.hhmm(new Date(Date.parse(a.at) || Date.now())), snippet: M.snippet(a.text) })));
    if (t.tokens) {
      const tok = el('span', 'tok', M.tokenLabel(t.tokens)), tip = el('div', 'tip', M.tokenTip(t.tokens, took));
      tok.tabIndex = 0;
      tok.setAttribute('aria-label', tip.textContent.replace(/\n/g, ', '));
      add(bar, tok, tip);
    }
    return bar;
  }
  /** A live turn with no answer yet: a short line and a breathing dot, hollow and yellow while the agent waits for you. */
  liveLine(t) {
    const m = this.meta, dot = el('span', 'dot');
    if (this.typing?.id !== t.id) this.typing = { id: t.id, arrived: Date.now() };
    dot.style.animationDelay = `${-(Date.now() % 1400)}ms`; // a redraw keeps its breath
    const body = appear(add(el('div', `body typing${m.state === 'blocked' ? ' wait' : ''}`), el('span', 'ln'), dot), this.typing, 'fade', motion.step);
    body.dataset.turn = t.id;
    body.setAttribute('aria-label', m.state === 'blocked' ? `${m.agentName} is waiting for you` : `${m.agentName} is working`);
    return body;
  }
  /** Reveals the answers that just arrived: each block was laid out once at full size; the answer's box is clipped at the
   *  revealed bottom every frame (so a chat stuck at its bottom follows through its own logic), and the line and dot sit there.
   *  At once instead for history, Reduce Motion, a hidden chat or window, and a chat not stuck at its bottom. */
  play() {
    cancelAnimationFrame(this.frame);
    const hidden = document.hidden || !this.log.offsetHeight;
    this.playing = this.playing.filter((p) => {
      if (M.instant({ arrived: p.item.arrived, shown: p.item.shown, reduced: still(), hidden, stuck: this.stuck })) { this.land(p, false); return false; }
      const blocks = [...p.md.children];
      Object.assign(p, { top: p.md.offsetTop, tops: blocks.map((b) => b.offsetTop), heights: blocks.map((b) => b.offsetHeight) });
      p.plan = M.plan(p.heights.map((h) => h / motion.line), motion.speed);
      return true;
    });
    const frame = () => {
      if (!this.stuck || document.hidden) return this.finish();
      this.playing = this.playing.filter((p) => this.reveal(p));
      if (this.playing.length) this.frame = requestAnimationFrame(frame);
    };
    if (this.playing.length) frame();
  }
  /** One frame of an answer's reveal; false once it is whole. */
  reveal(p) {
    const r = M.revealed(p.plan, Date.now() - p.item.from), i = r.index;
    if (i >= p.plan.length) { this.land(p, true); return false; }
    const shown = 1 - (1 - r.progress) ** 2, bottom = r.progress > 0 || !i ? p.tops[i] + p.heights[i] * shown : p.tops[i - 1] + p.heights[i - 1];
    p.md.style.height = `${Math.max(0, bottom - p.top)}px`;
    p.ln.style.height = `${Math.max(0, bottom - 2)}px`;
    p.dot.style.top = `${bottom}px`;
    return true;
  }
  /** The answer whole: the action bar fades in and the dot moves to it and settles (`settle`), or all at once. */
  land(p, settle) {
    p.item.shown = true;
    p.md.style.height = p.ln.style.height = p.dot.style.top = '';
    p.body.classList.remove('playing');
    if (settle && !still()) p.body.classList.add('landing');
  }
  /** Every reveal whole at once (the reader scrolled away, the window went to the background). */
  finish() { cancelAnimationFrame(this.frame); this.playing.forEach((p) => this.land(p, false)); this.playing = []; }
  /** A reply's quote was clicked: the answer it quotes, if it is in the chat, scrolls into view. */
  showQuoted(snip) {
    const want = snip.replace(/…$/, ''), a = [...this.col.querySelectorAll('.body')].findLast((b) => b.answerText && M.snippet(b.answerText).startsWith(want));
    a?.scrollIntoView({ block: 'center', behavior: still() ? 'auto' : 'smooth' });
  }
  /** A part of the user message: the user's bubble (its screenshots on top), a note from another agent, or a divider that
   *  opens on a compaction's summary. A note about how a turn went is one quiet line (a click opens what it said; an
   *  approval gets Review, `host.openPane(pane)`, which opens the pane and its own card); a note with words is an incoming
   *  bubble with the sender's face, three lines until a click. `host.noteZur(from)`: the sender's pixel avatar as a canvas
   *  (`face`, freestanding) and colour (#rrggbb), or null for a sender that is no Zur. */
  user(n, id, at) {
    if (n.kind === 'user') {
      // A reply shows its quote above the text (a click goes to the answer), without the prefix it was sent with.
      const r = M.parseReply(n.text), q = r && el('button', 'q', r.snippet), text = r ? r.text : n.text;
      if (q) { q.type = 'button'; q.title = `Reply to the answer of ${r.time}`; q.onclick = () => this.showQuoted(r.snippet); }
      return add(el('div', `bubble${n.images.length ? ' img' : ''}`), n.images.length && this.shots(n.images), q, text && el('div', 't', text));
    }
    const open = !!this.open.get(id);
    if (n.kind === 'summary') {
      const b = el('button', `divider${open ? ' open' : ''}`);
      b.setAttribute('aria-expanded', open);
      b.onclick = () => this.toggle(id, false);
      b.append(el('span', '', 'Earlier conversation summarized'));
      return open ? add(el('div', 'summed'), b, markdown(n.text)) : b;
    }
    const zur = this.host.noteZur?.(n.from), name = n.from.replace(/@[^@]*$/, '') || n.from, status = M.noteStatus(n.text);
    const face = add(el('span', 'nf'), zur?.face || name[0]?.toUpperCase());
    if (status) {
      const time = at && !isNaN(Date.parse(at)) ? new Date(at).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' }) : '';
      const row = el('div', `nev ${status.kind}${open ? ' open' : ''}`), h = el(status.detail ? 'button' : 'div', 'h'), chv = status.detail && app.icon('chev', 8, 2);
      if (chv) chv.setAttribute('class', 'chv');
      add(h, face, el('b', '', name), el('span', 'v', status.verb), el('span', 'sp'), time && el('span', 'tm', time), chv);
      if (status.detail) { h.onclick = () => this.toggle(id, false); h.setAttribute('aria-expanded', open); }
      h.setAttribute('aria-label', `${name} ${status.verb}${status.detail ? `: ${status.detail}` : ''}`);
      const review = status.kind === 'blocked' && status.pane && this.host.openPane && el('button', 'review', 'Review');
      if (review) review.onclick = () => this.host.openPane(status.pane);
      return add(row, add(el('div', 'line'), h, review), open && el('div', 'd', status.detail));
    }
    const row = el('div', 'nbub'), bb = el('button', `bb${open ? ' open' : ''}`), nm = el('div', 'nm', name), t = el('span', 't', n.text);
    if (zur?.color) nm.style.setProperty('--c', zur.color);
    bb.append(t, el('span', 'more', 'More'));
    bb.onclick = () => this.toggle(id, false);
    bb.title = open ? 'Show less' : 'Show the whole note';
    bb.setAttribute('aria-label', `Note from ${name}: ${n.text}`);
    // "More" only when the three lines cut it, measured once the redraw has put it in the page.
    queueMicrotask(() => bb.classList.toggle('long', open || t.scrollHeight > t.clientHeight + 1));
    return add(row, face, add(el('div', 'col'), nm, bb));
  }
  /** A note in the lead's work fold: a status note is its quiet line, words "🐧 reshiram: WORDS" (two lines until a click), a
   *  repeat "✓ 🐧 reshiram finished its turn · same report". */
  noteStep(s) {
    const n = s.note, status = M.noteStatus(n.text), box = el('div', 'step');
    if (status && !s.repeats) return add(box, this.user(n, `n:${s.id}`));
    const id = `n:${s.id}`, open = !!this.open.get(id), zur = this.host.noteZur?.(n.from), name = n.from.replace(/@[^@]*$/, '') || n.from;
    const b = el(s.repeats ? 'div' : 'button', `nline${s.repeats ? ' rep' : ''}${open ? ' open' : ''}`);
    const words = s.repeats ? ` ${status?.verb || 'said it again'} · same report` : `: ${n.text}`;
    add(b, s.repeats && el('span', 'ck', '✓'), add(el('span', 'nf'), zur?.face || name[0]?.toUpperCase()), add(el('span', 't'), el('b', '', name), words));
    if (!s.repeats) { b.onclick = () => this.toggle(id, false); b.setAttribute('aria-expanded', open); }
    b.setAttribute('aria-label', s.repeats ? `${name} ${status?.verb || 'said it again'}, the same report` : `Report from ${name}: ${n.text}`);
    return add(box, b);
  }
  /** A message's screenshots, from `host.pasteThumb(path, max)` (the daemon's ui.paste_thumb): one wide, several in two
   *  columns; a click shows it whole. One the Mac no longer has is a quiet placeholder. */
  shots(paths) {
    const box = el('div', `shots${paths.length > 1 ? ' grid' : ''}`);
    for (const p of paths) {
      const s = el('button', 'shot'), got = thumb(this.host, p, 512);
      s.title = p;
      s.setAttribute('aria-label', 'Screenshot');
      const show = (r) => { if (!r) return s.replaceWith(add(el('span', 'gone'), app.icon('image', 13), el('span', '', 'Screenshot no longer on the Mac'))); const i = el('img'); i.alt = ''; i.src = r; s.append(i); s.onclick = () => lightbox(this.host, p, r); };
      box.append(s);
      if (got.done) show(got.value); else { s.classList.add('loading'); got.then((r) => { s.classList.remove('loading'); show(r); }); }
    }
    return box;
  }
  counts(c) { return [el('span', 'plus', `+${c.added}`), el('span', 'minus', `−${c.removed}`)]; }
  step(items, live) {
    const box = el('div', 'step');
    if (items[0].kind !== 'tool') { box.append(appear(markdown(items[0].text || ''), items[0], 'fade', motion.step)); return box; }
    const id = `s:${items[0].id}`, open = !!this.open.get(id), b = el('button', `calls${open ? ' open' : ''}`), bad = items.filter((i) => !i.ok).length, chv = app.icon('chev', 8, 2);
    chv.setAttribute('class', 'chv');
    add(b, el('span', '', M.summary(items)), bad && el('span', 'fail', `· ${bad} failed`), chv);
    b.setAttribute('aria-expanded', open);
    b.onclick = () => this.toggle(id, false);
    box.append(b);
    for (const i of open ? items : live ? items.filter((x) => x.result === undefined) : []) box.append(this.call(i));
    return box;
  }
  call(i) {
    const box = el('div'), id = `c:${i.id}`, open = !!this.open.get(id), b = el('button', 'call'), input = i.input || '', isFile = /^([A-Za-z]:[\\/]|\/)\S*$/.test(input);
    if (i.title) b.append(el('span', '', i.title)); else b.append(el('span', '', i.tool || ''), el('span', `mono${isFile ? ' file' : ''}`, isFile ? input.split(/[\\/]/).pop() : input.split('\n')[0].slice(0, 160)));
    b.title = input.slice(0, 600);
    if (i.edits?.length) b.append(...this.counts(M.counts(i.edits)));
    if (i.result === undefined) b.append(app.spinner(9)); else if (!i.ok) b.append(add(el('span', 'fail'), app.icon('x', 10, 2)));
    b.onclick = () => this.toggle(id, false);
    box.append(b);
    if (!open) return box;
    if (i.title && input) box.append(el('div', 'out', input));
    for (const e of i.edits || []) {
      // shortcut: shows the removed lines, then the added ones; the Mac lines them up and colors the syntax.
      const d = el('div', 'out diff'), side = (s, c, sign) => (s || '').split('\n').slice(0, 400).forEach((l, n, all) => { if (l || n < all.length - 1) d.append(el('div', c, `${sign} ${l}`)); });
      side(e.old, 'del', '−'); side(e.new, 'add', '+');
      box.append(d);
    }
    if (i.result && (!i.edits?.length || !i.ok)) box.append(el('div', `out${i.ok ? '' : ' bad'}`, i.result));
    return box;
  }
  /** The permission prompt the card shows: its id, what it wants and, once the terminal shows it, its menu. Only
   *  from a host that answers by prompt (answerOption); others get Deny and Allow. */
  permission() {
    const m = this.meta, r = m.record;
    if (m.state !== 'blocked' || !m.permission || !this.host.answerOption || !r?.prompt) return null;
    return { prompt: r.prompt, title: r.title, detail: r.detail, msg: r.msg, options: r.options || [] };
  }
  answer(p, key) {
    this.armed = null;
    this.host.answerOption(key === 'no' ? 'no' : String(key), p.prompt);
    this.leaveCard();
  }
  /** The keyboard back to the message box. */
  leaveCard() {
    this.armedPrompt = null;
    this.drawAsk();
    this.input.text.focus();
  }
  press(p, n) {
    const r = M.pressOption(this.armed, n, p.options);
    if (r.answer) return this.answer(p, r.answer);
    this.armed = r.armed;
    this.drawAsk();
    setTimeout(() => { if (this.armed === r.armed) { this.armed = null; this.drawAsk(); } }, 4050);
  }
  /** The approval card above the composer: what the prompt wants, the command, its options in a 2×2 grid. */
  approvalCard(p) {
    // Armed only for this very prompt (drawAsk drops one armed for a prompt that was replaced).
    const armed = this.armedPrompt === p.prompt;
    const c = el('div', `card2 approve${armed ? ' armed' : ''}`), head = el('div', 'head'), grid = el('div', 'opts');
    if (armed) {
      // Focusable, and its keys live, only once Ctrl/Cmd+Shift+Y armed it: a click never does.
      c.tabIndex = -1;
      c.onkeydown = (e) => {
        const k = M.approvalKey(e, this.armedPrompt === p.prompt, p.options);
        if (k == null) { if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); this.leaveCard(); } return; }
        e.preventDefault();
        e.stopPropagation();
        if (k === 'no') this.answer(p, 'no'); else this.press(p, k);
      };
    }
    const open = el('button', 'link', 'Open terminal ›');
    open.onclick = () => this.host.showTerminal();
    add(head, app.icon('hand', 14), el('b', '', p.title || 'Needs your permission'), el('span', 'grow'), open);
    c.append(head);
    if (p.msg) c.append(el('div', 'msg', p.msg));
    if (p.detail) c.append(el('pre', 'detail', p.detail));
    if (!p.options.length) { c.append(el('small', '', 'Waiting for the prompt’s menu…')); return c; }
    p.options.forEach((label, i) => {
      const n = i + 1, armed = this.armed?.n === n, lower = label.toLowerCase(), warning = this.host.optionWarning?.(n, p.options);
      const tone = n === 1 ? ' primary' : lower.startsWith('no') ? ' danger' : M.isAutoMode(label) || warning || /always|ask again/.test(lower) ? ' caution' : '';
      const b = el('button', `btn opt${tone}`);
      add(b, el('span', 'n', String(n)), el('span', '', armed ? `Press ${n} again to switch to auto mode` : label));
      b.title = label;
      b.onclick = () => this.press(p, n);
      const cell = add(el('div', 'cell'), b);
      if (warning) cell.append(el('small', 'warn', warning));
      grid.append(cell);
    });
    c.append(grid, el('small', 'hint', `${armed ? '' : 'Ctrl+Shift+Y for the keyboard: '}1–${p.options.length} pick · Esc No · Ctrl+Enter Yes`));
    return c;
  }
  /** `claim`: Ctrl/Cmd+Shift+Y just armed the card, so it takes the keyboard. Otherwise a redraw gives the card the
   *  keyboard back only if it had it: a new card or a status update never takes it from the message box. */
  drawAsk(claim = false) {
    const had = this.ask.contains(document.activeElement);
    if (!claim && !had) this.armedPrompt = null;
    // Another prompt replaced the armed one: the keyboard goes back to the message box; Ctrl/Cmd+Shift+Y arms the new card.
    const gone = this.armedPrompt && this.armedPrompt !== this.permission()?.prompt;
    if (gone) this.armedPrompt = null;
    this.redrawing = true;
    try { this.drawCards(); } finally { this.redrawing = false; }
    if (this.armedPrompt) this.ask.querySelector('.approve')?.focus();
    else if (gone && had) this.input.text.focus();
  }
  drawCards() {
    const m = this.meta, q = this.live && this.data.items.findLast((i) => i.questions?.length && i.result === undefined);
    if (q && !this.answered.has(q.id)) { if (this.ask.dataset.q !== q.id) { this.ask.dataset.q = q.id; this.question(q, []); } return; }
    delete this.ask.dataset.q;
    this.ask.replaceChildren();
    if (m.state !== 'blocked') return;
    const p = this.permission();
    if (p) { this.ask.append(this.approvalCard(p)); return; }
    const c = el('div', 'card2 wait'), b = (t, f, cls = 'btn') => { const x = el('button', cls, t); x.onclick = f; return x; };
    add(c, app.icon('hand', 14), el('span', 't', m.record?.msg || 'Waiting for you'), ...(m.permission ? [b('Deny', () => this.host.answerPermission(false)), b('Allow', () => this.host.answerPermission(true), 'btn primary')] : [b('Answer in Terminal', () => this.host.showTerminal())]));
    this.ask.append(c);
  }
  /** The keys Claude Code's question prompt takes, as the Mac's AgentQuestion.keys. */
  question(item, answers) {
    const qs = item.questions, q = qs[answers.length], last = answers.length === qs.length - 1, options = q.options || [], picks = new Set();
    const c = el('div', 'card2'), head = el('div', 'chips'), bar = el('div', 'bar'), other = el('input'), skip = el('button', 'btn', 'Skip'), next = el('button', 'btn primary', last ? 'Submit' : 'Continue');
    let typing = false;
    const press = async (keys) => { this.answered.add(item.id); this.drawAsk(); await this.host.press(keys); };
    skip.onclick = () => press(['\x1b']);
    add(head, el('small', '', `${q.header || 'Question'}${qs.length > 1 ? `  ${answers.length + 1} of ${qs.length}` : ''}`), el('span', 'grow'), skip);
    const rows = [...options, ...(q.multiSelect ? [] : [{ label: 'Other', other: true }])].map((o, n) => {
      const r = el('button', 'opt');
      r.append(add(el('span', 'col'), el('span', '', o.label), o.description && el('small', '', o.description)));
      r.setAttribute('aria-pressed', 'false');
      r.onclick = () => {
        if (o.other) { typing = true; picks.clear(); } else if (q.multiSelect) { if (!picks.delete(n)) picks.add(n); } else { picks.clear(); picks.add(n); typing = false; }
        show();
        if (typing) other.focus();
      };
      return r;
    });
    const show = () => { rows.forEach((r, n) => { const on = typing ? n === options.length : picks.has(n); r.classList.toggle('on', on); r.setAttribute('aria-pressed', on); }); other.hidden = !typing; next.disabled = typing ? !other.value.trim() : !picks.size; };
    other.placeholder = 'Your answer'; other.setAttribute('aria-label', 'Your answer'); other.oninput = show;
    other.onkeydown = (e) => { if (e.key === 'Enter' && !e.isComposing && !next.disabled) next.click(); };
    next.onclick = () => {
      const all = [...answers, typing ? [`${options.length + 1}`, other.value.replace(/[\x00-\x1f\x7f]/g, ' '), '\r'] : [...[...picks].sort((a, b) => a - b).map((n) => `${n + 1}`), ...(q.multiSelect ? ['\t'] : [])]];
      if (!last) return this.question(item, all);
      press([...all.flat(), ...(qs.length > 1 || qs.some((x) => x.multiSelect) ? ['1'] : [])]);
    };
    bar.append(next);
    add(c, head, el('b', '', q.question), ...rows, other, bar);
    this.ask.replaceChildren(c);
    show();
  }
  drawUnder() {
    footer(this.under, this.meta.path, { live: this.live, usage: this.data.usage, extra: this.problem ? el('span', 'bad', this.problem) : undefined });
  }
}

  root.ZurafaChat = { setup: (a) => Object.assign(app, a), Chat, composer, controls, footer, markdown, motion };
})(globalThis);
