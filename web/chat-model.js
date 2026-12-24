// A conversation from `zurafa-orch follow` lines, as turns: the Swift package's ChatModel. No DOM, so it runs under node --test.
(function (root) {
  /** Adds one `zurafa-orch follow` line to a chat. */
  function chatLine(chat, v) {
    if (v.kind === 'mode') chat.statusOnly = v.mode === 'status';
    else if (v.kind === 'settings') { for (const k of ['model', 'effort', 'mode']) if (v[k]) chat.settings[k] = v[k]; }
    else if (v.kind === 'usage') {
      if (v.window > 0 && v.context !== undefined) chat.usage.context = v.context / v.window;
      if (v.limit !== undefined) chat.usage.limit = v.limit / 100;
      if (v.limitMinutes) chat.usage.hours = Math.floor(v.limitMinutes / 60);
    }
    // The whole current turn so far (replaces): the turn of the last user item, or the start before any.
    else if (v.kind === 'tokens') { if (v.output >= 0) chat.tokens[chat.items.findLast((i) => i.kind === 'user')?.id ?? 'start'] = { output: v.output, input: v.input, cache: v.cache, model: v.model }; }
    else if (v.kind === 'result') {
      const item = chat.byId.get(v.for);
      if (item) Object.assign(item, { result: v.text || '', ok: v.ok !== false, end: v.at });
    } else if (['user', 'assistant', 'tool'].includes(v.kind) && v.id && !chat.byId.has(v.id)) {
      const item = { ...v, ok: true };
      chat.byId.set(v.id, item);
      chat.items.push(item);
    }
    return chat;
  }
  const newChat = () => ({ items: [], byId: new Map(), from: 0, statusOnly: false, settings: {}, usage: {}, tokens: {} });
  /** Adds a host's read reply `{ lines, next, over }`; `over` (or, from hosts that don't page, a `next` before what
   * was read) starts the chat over. Returns the items that came after what the chat had: none on a start over. */
  function read(chat, r) {
    if (r.over || r.next < chat.from) { chat.items.length = 0; chat.byId.clear(); chat.tokens = {}; }
    const had = chat.items.length;
    for (const l of r.lines) { try { chatLine(chat, JSON.parse(l)); } catch { /* not a chat line */ } }
    chat.from = r.next;
    return had ? chat.items.slice(had) : [];
  }
  /** The chat again from every line read (older pages first), still reading on where it was. */
  const rebuild = (chat, lines) => { const d = newChat(); read(d, { lines, next: chat.from }); return d; };

  /** `tokens`: the chat's tallies by turn id (chat.tokens); a turn gets its own as `t.tokens`. */
  function turns(items, live, tokens = {}) {
    const out = [];
    for (const i of items) {
      if (i.kind === 'user') { out.push({ id: i.id, user: i, notes: userNotes(i.text), work: [] }); continue; }
      if (!out.length) out.push({ id: 'start', work: [] });
      out[out.length - 1].work.push(i);
    }
    out.forEach((t, n) => { if (!(live && n === out.length - 1) && t.work.at(-1)?.kind === 'assistant') t.answer = t.work.pop(); if (tokens[t.id]) t.tokens = tokens[t.id]; });
    return joinRepeats(out);
  }
  /** A note goes into the lead's work fold (the Swift UserNote.inFold): from another agent, but not a blocked or error line. */
  const inFold = (n) => n.kind === 'note' && !['blocked', 'error'].includes(noteStatus(n.text)?.kind);
  /** As the Swift joinRepeats: marks in `t.repeats` ("ITEM#INDEX") the notes that only repeat one from the same sender in the
   *  last 10 minutes (the same words, or "finished its turn" whose words are empty or begin the sender's report), and joins
   *  a turn of nothing but repeats whose answer is short (≤ 200 characters) to the one before as its work (`t.joined`). Display only; blocked and error never repeat. */
  function joinRepeats(turns) {
    const squeeze = (s) => (s || '').replace(/‹/g, '<').split(/\s+/).filter(Boolean).join(' '), out = [], seen = [];
    for (const t of turns) {
      t.repeats = new Set(); t.joined = 0;
      const at = Date.parse(t.user?.at);
      if (!t.user || isNaN(at)) { out.push(t); continue; }
      let all = t.notes.length > 0;
      t.notes.forEach((n, i) => {
        if (!inFold(n)) { all = false; return; }
        const status = noteStatus(n.text), text = squeeze(n.text), detail = squeeze(status?.detail).replace(/…$/, '');
        const repeats = seen.some((s) => s.from === n.from && at - s.at <= 600000 && (s.text === text || (status?.kind === 'finished' && s.words && s.text.startsWith(detail))));
        if (repeats) t.repeats.add(`${t.user.id}#${i}`); else all = false;
        seen.push({ from: n.from, text, words: !status, at });
      });
      const short = [...(t.answer?.text || '').trim()].length <= 200; // the Swift shortAnswer: a longer answer keeps its row
      const before = all && short && out.at(-1);
      if (before) {
        before.work.push(t.user, ...t.work, ...(t.answer ? [t.answer] : []));
        t.repeats.forEach((k) => before.repeats.add(k));
        before.joined += 1 + t.joined;
      } else out.push(t);
    }
    return out;
  }
  /** The fold's steps (the Swift ChatTurn.steps): the notes that opened the turn and those of joined turns where they came,
   *  each `{ note, repeats, id }`, and the work as `steps` groups it. */
  function foldSteps(t) {
    const notes = (item) => userNotes(item.text).flatMap((n, i) => (inFold(n) ? [{ note: n, repeats: !!t.repeats?.has(`${item.id}#${i}`), id: `${item.id}#${i}` }] : []));
    const out = t.user ? notes(t.user) : [];
    let run = [];
    for (const i of t.work) {
      if (i.kind === 'user') { out.push(...steps(run), ...notes(i)); run = []; } else run.push(i);
    }
    return out.concat(steps(run));
  }
  /** The fold's line around the face of the sender whose notes opened the turn (the Swift ChatTurn.foldTitle): `{ head, from,
   *  tail }`, from null for a turn no note opened. `took` is how long it worked ('2s'), or null. */
  function foldTitle(t, name, took) {
    const from = [...new Set((t.notes || []).filter(inFold).map((n) => n.from.replace(/@[^@]*$/, '') || n.from))];
    if (!from.length) return { head: took ? `${name} worked for ${took}` : t.work.length ? `${name} worked · ${t.work.length} steps` : `${name} worked`, from: null, tail: '' };
    return { head: `${name} · ${from.length > 1 ? 'Reports' : 'Report'} from`, from: from[0], tail: (from.length > 1 ? ` +${from.length - 1}` : '') + (took ? ` · ${took}` : '') };
  }
  const joinedLabel = (t) => (!t.joined ? null : t.joined === 1 ? '+1 report' : `+${t.joined} reports`);
  /** Whether the chat shows the last turn as live (the Swift ChatLog.liveForChat): while the agent works or waits, and for up to
   * 2 s after it stopped (`endedAt`, ms) until its answer is read, so the typing bubble stays until the answer takes its place. */
  const liveForChat = (items, live, endedAt, now = Date.now()) => live || (endedAt > now - 2000 && items.at(-1)?.kind !== 'assistant');
  /** A user message's parts in order, as the Swift package's userNotes: `{ kind: 'note', from, text }` for each note Zurafa
   * typed in from another agent (`<zurafa from="X">TEXT</zurafa>`), `{ kind: 'user', text, images }` for the text around them
   * (without `<pasted_content>` wrappers and screenshot lines), or one `{ kind: 'summary', text }` for a compaction's summary. */
  function userNotes(text) {
    const t = (text || '').trim();
    if (t.startsWith('This session is being continued from a previous conversation')) return [{ kind: 'summary', text: t }];
    const bare = t.replace(/<\/?pasted_content[^>]*>/g, ''), out = [];
    const typed = (s) => {
      const images = [];
      s = s.replace(/^\s+/, '');
      // "@/abs/path/zurafa-paste-….png" tokens: the iPhone put them ahead of the text on one line.
      for (let m; (m = /^@((?:\/|[A-Za-z]:[\\/])\S*[\\/]zurafa-paste-[^\\/\s]*\.(?:png|jpe?g))(?=\s|$)[ \t]*/.exec(s)); s = s.slice(m[0].length)) images.push(m[1]);
      const rest = s.split('\n').filter((l) => { const p = /^@(.+[\\/]zurafa-paste-[^\\/]*\.(?:png|jpe?g))$/.exec(l.trim()); if (p) images.push(p[1]); return !p; }).join('\n').trim();
      if (rest || images.length) out.push({ kind: 'user', text: rest, images });
    };
    let at = 0;
    for (const m of bare.matchAll(/<zurafa from="([^"]*)">([\s\S]*?)<\/zurafa>/g)) {
      typed(bare.slice(at, m.index));
      // "captain NAME" is a Zur, "t30 zur: NAME" a Zur's pane, "t45 LABEL" a crew pane.
      out.push({ kind: 'note', from: m[1].replace(/^captain /, '').replace(/^t\d+ (?:zur: )?/, ''), text: m[2].trim() });
      at = m.index + m[0].length;
    }
    typed(bare.slice(at));
    return out;
  }
  /** A note about how another agent's turn went, as the Swift package's noteStatus: `{ kind, verb, detail, pane }` for
   *  zurafa-orch's own notes ("finished its turn: WORDS", "is blocked (KIND)", "hit an error: WORDS", "exited (exit N)", maybe
   *  ending "; see zurafa read PANE"), shown as one line; null for a note with words of its own (a bubble). */
  function noteStatus(text) {
    let t = (text || '').trim(), pane = null;
    const see = /;\s*see zurafa read (\S+)$/.exec(t);
    if (see) { pane = see[1]; t = t.slice(0, see.index); }
    const after = (p) => !t.startsWith(p) ? null : t.length === p.length ? '' : t.startsWith(': ', p.length) ? t.slice(p.length + 2) : null;
    let d, m;
    if ((d = after('finished its turn')) !== null) return { kind: 'finished', verb: 'finished its turn', detail: d, pane };
    if ((d = after('hit an error')) !== null) return { kind: 'error', verb: 'hit an error', detail: d, pane };
    if ((m = /^is blocked \(([^)]*)\)$/.exec(t))) return { kind: 'blocked', verb: m[1] === 'permission' ? 'needs approval' : 'is waiting for you', detail: '', pane };
    if (t === 'is waiting on a dialog on its device') return { kind: 'blocked', verb: 'is waiting on a dialog', detail: '', pane };
    if (/^exited(?: \(exit -?\d+\))?$/.test(t)) return { kind: 'exited', verb: t, detail: '', pane };
    return null;
  }
  /** What the agent says, and the calls it makes in between as one group each. */
  function steps(work) {
    const out = [];
    for (const i of work) { if (i.kind === 'tool' && out.at(-1)?.[0].kind === 'tool') out.at(-1).push(i); else out.push([i]); }
    return out;
  }
  function summary(items) {
    const kinds = { command: 'bash shell exec exec_command local_shell terminal execute_code', read: 'read view notebookread read_file', search: 'grep glob search find ls search_files', web: 'webfetch websearch web_search fetch' };
    const n = new Map();
    for (const i of items) {
      if (i.edits?.length) continue;
      const k = Object.keys(kinds).find((x) => kinds[x].split(' ').includes((i.tool || '').toLowerCase())) || 'other';
      n.set(k, (n.get(k) || 0) + 1);
    }
    const files = new Set(items.flatMap((i) => i.edits || []).map((e) => e.path)).size;
    if (files) n.set('edit', files);
    const say = { command: (c, s) => `ran ${c} command${s}`, read: (c, s) => `read ${c} file${s}`, search: (c, s) => `searched ${c} time${s}`, web: (c, s) => `looked up ${c} page${s}`, edit: (c, s) => `edited ${c} file${s}`, other: (c, s) => `used ${c} other tool${s}` };
    const text = [...n].map(([k, c]) => say[k](c, c === 1 ? '' : 's')).join(' · ');
    return text && text[0].toUpperCase() + text.slice(1);
  }
  /** Lines an edit adds and removes, past the lines its start and end share. */
  function counts(edits) {
    const t = { added: 0, removed: 0 };
    for (const e of edits || []) {
      const lines = (s) => { const l = (s || '').split('\n'); if (l.at(-1) === '') l.pop(); return l; };
      const a = lines(e.old), b = lines(e.new);
      while (a.length && b.length && a[0] === b[0]) { a.shift(); b.shift(); }
      while (a.length && b.length && a.at(-1) === b.at(-1)) { a.pop(); b.pop(); }
      t.removed += a.length; t.added += b.length;
    }
    return t;
  }
  function duration(ms) {
    const s = Math.max(1, Math.round(ms / 1000));
    return s < 60 ? `${s}s` : s % 60 ? `${Math.floor(s / 60)}m ${s % 60}s` : `${s / 60}m`;
  }
  /** The first `@NAME` in `text` naming one of `zurs`, and the text without it (as the Mac's Completion.zurTag).
   * A file or folder of that name in `files` keeps it a file mention. */
  function zurTag(text, zurs, files = []) {
    const words = text.split(' ');
    const i = words.findIndex((w) => w[0] === '@' && zurs.includes(w.slice(1)) && !files.includes(w.slice(1)) && !files.includes(`${w.slice(1)}/`));
    if (i < 0) return null;
    return { zur: words[i].slice(1), text: words.filter((_, j) => j !== i).join(' ').replace(/  /g, ' ').trim() };
  }
  const isAutoMode = (label) => /auto mode/i.test(label || '');
  /** Option 1 says Yes, not "always", "don't ask again" or auto mode. */
  const plainYes = (labels) => { const l = (labels[0] || '').toLowerCase().replace(/’/g, "'"); return l.startsWith('yes') && !/auto mode|always|don't ask again/.test(l); };
  /** A key on the approval card: an option's number, 'no', or null (not the card's). Only while Ctrl/Cmd+Shift+Y
   *  `armed` it: the message box never answers, since every message starts in an empty box. Plain Enter never
   *  approves, Ctrl/Cmd+Enter only a plain Yes. */
  function approvalKey(e, armed, labels) {
    if (!armed || !labels?.length || e.altKey || e.isComposing) return null;
    const cmd = e.ctrlKey || e.metaKey;
    if (e.key === 'Escape') return cmd || e.shiftKey ? null : 'no';
    if (e.key === 'Enter') return cmd && !e.shiftKey && plainYes(labels) ? 1 : null;
    const n = /^[1-9]$/.test(e.key) && !cmd ? Number(e.key) : 0;
    return n && n <= labels.length ? n : null;
  }
  /** A press of option `n`: auto mode takes a second press within 4 s. Returns { answer } or { armed }. */
  function pressOption(armed, n, labels, now = Date.now()) {
    if (!isAutoMode(labels[n - 1])) return { answer: n };
    if (armed && armed.n === n && now < armed.until) return { answer: n };
    return { armed: { n, until: now + 4000 } };
  }
    /** The composer's attachments with what a pick, drop or paste gave back (`{path, name, size, thumb}` or `{name, error}`),
   * at most 10 files in a message: more come back as errors. */
  function attachAdd(items, got) {
    let room = 10 - items.filter((i) => i.path).length;
    return [...items, ...got.map((g) => (g.path && room-- <= 0 ? { name: g.name, error: `${g.name}: at most 10 files in a message` } : g))];
  }
  /** What goes to the agent: `@path` of each attached file, then the text, as the Mac's submit. */
  const attachText = (items, text) => [...items.filter((i) => i.path).map((i) => `@${i.path}`), text.trim()].filter(Boolean).join(' ');
  const fileSize = (n) => (n < 1024 * 1024 ? `${Math.max(1, Math.round(n / 1024))} KB` : `${(n / 1048576).toFixed(1)} MB`);
  /** 86, 1.4k, 12k, 1.2M: k with one decimal under 10k, none above; M the same. The tooltip keeps the decimal under 100
   *  (`under`), as the spec's "Input 12.4k · Cache 186k". */
  function compact(n, under = 10) {
    const f = (v, u) => (v < under ? `${+v.toFixed(1)}${u}` : `${Math.round(v)}${u}`);
    return n < 1000 ? String(n) : n < 999500 ? f(n / 1000, 'k') : f(n / 1e6, 'M');
  }
  const tokenLabel = (t) => `${compact(t.output)} tokens`;
  /** The tokens' tooltip: "Output 1,412" / "Input 12.4k · Cache 186k" / "Model claude-opus-5-5 · 14s", each part only if known. */
  const tokenTip = (t, took) => [`Output ${t.output.toLocaleString('en-US')}`,
    [t.input !== undefined && `Input ${compact(t.input, 100)}`, t.cache !== undefined && `Cache ${compact(t.cache, 100)}`].filter(Boolean).join(' · '),
    [t.model && `Model ${t.model}`, took].filter(Boolean).join(' · ')].filter(Boolean).join('\n');

  /** An answer's first line as plain text, at most 120 characters (… when cut): what a reply quotes. */
  function snippet(text) {
    const plain = (l) => (/^\s*(```|~~~)/.test(l) ? '' : l.replace(/^\s*(?:#{1,6}\s+|>\s?|[-*+]\s+(?:\[[ xX]\]\s+)?|\d+[.)]\s+)/, '')
      .replace(/\[([^\]]*)\]\([^)]*\)/g, '$1').replace(/\*\*|__|~~|`/g, '').replace(/(?<![\w*])\*([^*\s][^*]*)\*(?!\w)/g, '$1').trim());
    const line = [...(text || '').split('\n').map(plain).find(Boolean) || ''];
    return line.length > 120 ? `${line.slice(0, 120).join('').trimEnd()}…` : line.join('');
  }
  /** "HH:MM" (24 h) of a time. */
  const hhmm = (d) => `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
  /** What a reply sends ahead of the typed text. */
  const replyQuote = (time, snip) => `> [Reply ${time}] ${snip}\n\n`;
  /** A sent reply's quote and the typed text after it, or null for a message that is no reply. */
  function parseReply(text) {
    const m = /^> \[Reply (\d{1,2}:\d{2})\] ([^\n]*)\n\n/.exec(text || '');
    return m && { time: m[1], snippet: m[2], text: text.slice(m[0].length) };
  }

  /** Reactions, local only: one of 👍 ❤️ ✓ per answer item id, kept in localStorage "chatReactions". */
  function reactions(store = globalThis.localStorage) {
    try { return JSON.parse(store?.getItem('chatReactions') || '{}') || {}; } catch { return {}; }
  }
  /** Sets `kind` on answer `id`, or takes it off when it is already that; returns the reaction now (or null). */
  function react(id, kind, store = globalThis.localStorage) {
    const all = reactions(store);
    if (all[id] === kind) delete all[id]; else all[id] = kind;
    try { store?.setItem('chatReactions', JSON.stringify(all)); } catch { /* storage full or off: this window keeps nothing */ }
    return all[id] || null;
  }

  /** An answer's reveal (Victini's A1): per block, min(lines × 220 ms, 900 ms) × S, the next 260 ms × S after; a block with
   *  more than 2 waiting behind it takes 250 ms and no pause. Returns each block's `{ start, duration }` in ms. */
  function plan(lines, S = 1.8) {
    let at = 0;
    return lines.map((n, i) => {
      const rush = lines.length - i - 1 > 2, duration = rush ? 250 : Math.min(n * 220, 900) * S, p = { start: at, duration };
      at += duration + (rush ? 0 : 260 * S);
      return p;
    });
  }
  /** Where a plan is at `t` ms: blocks before `index` are shown, block `index` is `progress` (0–1) in; index = length when done. */
  function revealed(p, t) {
    const i = p.findIndex((b) => t < b.start + b.duration);
    return i < 0 ? { index: p.length, progress: 1 } : { index: i, progress: Math.max(0, (t - p[i].start) / p[i].duration) };
  }
  /** Whether an answer shows at once: history (no `arrived`), already shown, Reduce Motion, a hidden window, or a chat not stuck at its bottom. */
  const instant = ({ arrived, shown, reduced, hidden, stuck }) => !arrived || !!shown || !!reduced || !!hidden || !stuck;

  root.ChatModel = { compact, tokenLabel, tokenTip, snippet, hhmm, replyQuote, parseReply, reactions, react, plan, revealed, instant, chatLine, newChat, read, rebuild, turns, inFold, foldSteps, foldTitle, joinedLabel, liveForChat, userNotes, noteStatus, steps, summary, counts, duration, zurTag, approvalKey, pressOption, isAutoMode, attachAdd, attachText, fileSize };
  if (typeof module !== 'undefined') module.exports = root.ChatModel;
})(globalThis);
