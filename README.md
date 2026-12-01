# zurafa-chat

A chat for the coding agents that run in a terminal (Claude Code, Codex, Pi and others), as a Swift package
for macOS 14 and iOS 17. It is the chat of [Zurafa](https://github.com/devjasha/Zurafa), and it knows no
Zurafa types. The chat views are macOS only; iOS gets the model, the motion and the avatars.

A terminal gives it:

- a `ChatAgent`: which agent a pane runs and what it is doing
- a `ChatFeed`: subclass it and feed it the transcript as JSON lines
- a `ChatHost`: what sending, pressing keys, answering a permission and opening a file do
- optionally `ChatTheme.current` for its colors, and `CompletionCatalog.run` for commands and models

Zurafa's connection is `PaneFeed.swift` and `Workspace.chatHost`.

## Use

    .package(url: "https://github.com/devjasha/zurafa-chat", branch: "main")
    .product(name: "AgentChat", package: "zurafa-chat")

Pin a `revision` instead of the branch for anything you ship. To try local edits in an app:
`swift package edit zurafa-chat --path <this checkout>`, and `swift package unedit zurafa-chat` after.

An app bundle must carry `AgentChat_AgentChat.bundle` and `Highlightr_Highlightr.bundle` in its Resources.

## Test

    swift test
