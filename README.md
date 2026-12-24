# zurafa-chat

A chat for the coding agents that run in a terminal (Claude Code, Codex, Pi and others): a Swift package
for macOS 14 and iOS 17, and plain JavaScript for web views (Zurafa for Windows). It is the chat of [Zurafa](https://github.com/devjasha/Zurafa), and it knows no
Zurafa types. The chat views are macOS only; iOS gets the model, the motion and the avatars.

A terminal gives it:

- a `ChatAgent`: which agent a pane runs and what it is doing
- a `ChatFeed`: subclass it and feed it the transcript as JSON lines
- a `ChatHost`: what sending, pressing keys, answering a permission and opening a file do
- optionally `ChatTheme.current` for its colors, and `CompletionCatalog.run` for commands and models

Zurafa's connection is `PaneFeed.swift` and `Workspace.chatHost`.

## Swift

    .package(url: "https://github.com/devjasha/zurafa-chat", branch: "main")
    .product(name: "AgentChat", package: "zurafa-chat")

Pin a `revision` instead of the branch for anything you ship. To try local edits in an app:
`swift package edit zurafa-chat --path <this checkout>`, and `swift package unedit zurafa-chat` after.

An app bundle must carry `AgentChat_AgentChat.bundle` and `Highlightr_Highlightr.bundle` in its Resources.

## JavaScript

`web/` is the same chat for a browser window, with no build step and no dependencies:

    "zurafa-chat": "github:devjasha/zurafa-chat#<commit>"

    <link rel="stylesheet" href="node_modules/zurafa-chat/web/chat.css">
    <script src="node_modules/zurafa-chat/web/chat-model.js"></script>
    <script src="node_modules/zurafa-chat/web/chat.js"></script>

Call `ZurafaChat.setup` once with the app's `icon`, `glyph`, `spinner`, `tool`, `pop` and `popRow`, plus
`title(agent)`, `branch(path)`, `copy(text)` and `open(url)`. Then `new ZurafaChat.Chat(host, key)` for each pane,
and put its `box` in the page. The host:

- `meta()`: the pane now: `{ agent, program, agentName, state, path, permission, record: { msg, prompt, title, detail, options } }`
- `read(from)`: transcript lines from an index, as `{ lines, next }`; `over: true` in it starts the chat over from `lines`
- optionally `hasEarlier()` and `earlier()`: whether older lines are left, and reading them: every line read so far, oldest first, or null
- `type(text)`: sends a message; resolves to a problem to show, or nothing
- `press(keys)`, `answerPermission(ok)`, `showTerminal()`, `change({ model, effort, mode })`
- optionally `zurs()`, `joinZur(name)` and `zurFace(name)`: the Zurs a message may tag ("@NAME"), joining one's crew, and a Zur's face as an element
- optionally `answerOption(key, prompt)` and `optionWarning(n, labels)`: with `answerOption`, a permission prompt is a
  card above the composer with what it wants, the command and its options. Click an option, or press Ctrl/Cmd+Shift+Y
  in the chat to give the card the keyboard: then 1–9 pick, Esc No, Ctrl/Cmd+Enter a plain Yes; auto mode takes a
  second press. The message box never answers, and a redraw or a new card never takes its keyboard. `key` is an option's number or "no", for
  prompt `prompt` only. `optionWarning` puts a warning under an option (Codex's "always"). Without them, Deny and
  Allow; plain Enter never approves.
- optionally `faces()`: more Zur names whose notes in the chat show their face (`zurFace`), as on the Mac `chatFaces`
- optionally `noteZur(from)`: a note sender's pixel avatar as a 12×12 canvas (shown freestanding) and its colour,
  `{ face, color }`, or null for a sender that is no Zur
- optionally `color()`: the agent's colour (#rrggbb) for the line, the dot, 👍 and reply quotes: its Zur's pixel colour, else
  its program's brand colour. Without it, the colour of `noteZur(agentName)`, else the ink
- optionally `openPane(pane)`: shows a pane; an approval note's Review button opens it (nothing is answered from the note)
- optionally `pasteThumb(path, max)`: a sent screenshot as `{ data, mime }` (base64), the daemon's `ui.paste_thumb`;
  max 0 is the whole file, for the lightbox. A rejection shows "Screenshot no longer on the Mac"
- optionally `attach`: `pick()`, `paths(files)` and `clipboard()`, each resolving to `[{ path, name, size, thumb }]` or `[{ name, error }]`,
  and `remote`, the host files are copied to (or null). With it the composer has a + menu, takes pasted and dropped files and
  sends each as `@path` before the text

The page defines the colors and fonts (`--ink`, `--soft`, `--accent`, `--i3`, `--i6`, `--i10`, `--i50`, `--mono`),
`.btn`, `.spinner` and the `spin`, `pulse` and `shimmer` animations. `composer`, `controls` and `footer` are
exported for a new-chat screen. Zurafa's connection is `apps/windows/renderer.js` (`chatHost`).

Messages render with `markdown()` in `web/chat.js`, which follows the Mac's `MarkdownBlock.parse`: a table's every
line starts with `|`, its separator holds only `|-: `, and it ends at the first line that doesn't start with `|`.
Where the web differs: a paragraph's lines break where the Mac joins them with a space; column alignment, `\|` in a
cell and `- [ ]`/`- [x]` boxes are web only; a table shows its first 500 rows, then "… N more rows"; a line over
4000 characters stays plain text. Everything goes in as text, and only `http(s)` links open (through `open(url)`).

## Test

    swift test
    npm test
