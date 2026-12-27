# Changelog

All notable changes to Vigil. Versions follow [Semantic Versioning](https://semver.org).

## Unreleased

### Added
- **A chat list with room to breathe.** The list is wider (about 320 px)
  and you can drag its edge to resize it; Vigil remembers. Titles get two
  lines, and the whole title shows on hover or keyboard focus.
- **Projects you can tell apart.** Each project has a header with a
  monogram badge ("SA" for shop-app) in a colour from your Omarchy theme,
  and how many chats need you or work, as a shape and a number
  (◆ 1 · ◇ 2). Board cards carry the same badge. Click a header, or press
  Enter or ←/→, to fold a project shut; Vigil remembers.
- **What matters first.** Projects with a chat that needs you come first,
  then working ones. Inside, chats that need you, then working, then the
  newest. Chats older than two days fold into "Earlier (n)".
- **Rows that show life.** A working chat says what it does now
  ("Editing Checkout.tsx"), changing with a soft fade, with a slowly
  breathing mark and its last steps as dots. Chats that need you have a
  bar in the theme's attention colour. Done chats are quieter. "Less
  movement" turns the motion off.
- **Alt+↑ / Alt+↓** open the chat above or below, from anywhere.
- The open chat has a filled background and a bar, and the Board sits at
  the top as a card with a big "need you" count.
- **Usage.** The Usage button under the chat list, or /usage, shows how
  much you used Claude today and in the last 7 days, in big numbers:
  tokens in and out, cache, a small bar per day, the model mix, and the
  projects and chats that used the most. Read from your chat logs on this
  computer, never sent anywhere. Plan limits are not shown: Claude Code
  doesn't share them with other apps, so the panel says where to see them.
- **A little colour.** Each step in a chat shows what kind it is, in a
  calm colour from your Omarchy theme, always with a shape and a word:
  $ Run (green), ✎ Edit (blue), ⌕ Read and Search (cyan, quieter),
  ⇄ Agent and Message (magenta), ⊕ Web (orange), ✦ Skill. Commands show
  the program in colour, flags dimmer, paths and strings softly tinted.
  Ids (tasks, agents, commits) are short chips: hover for the whole id,
  click to copy. Code in replies gets light colour for keywords, strings
  and numbers, with comments in quiet italics. Every colour is checked
  to read as text (WCAG AA). In a grey theme, each grey palette colour
  gives way to a calm built-in hue. "Less colour" in Aa turns it all grey.
- **A better / menu.** It lists every skill Claude can use in the chat's
  folder (this project's, yours, Anthropic's and installed plugins'), with
  your own commands, and matches loosely: /mkth finds
  omarchy-make-theme. Each shows its one-line description and whose it is
  ("yours", "this project", or the plugin's name).
- **The board.** Vigil opens on every Claude Code chat as a card, across
  projects. Chats that need you come first, then the ones working, then the
  last 24 hours. Each card says its state in a large word with a shape
  (Needs your OK, Your turn, Working, Done, Stopped), what it does now, and
  its last steps as they happen.
- **Stop and steer from the card.** Working cards have Stop and a "Tell it"
  box to change course. Chats Vigil runs stop at once. Chats in a terminal
  use an opt-in Claude Code hook (Aa → Terminal chats) that hands your
  words to Claude at its next step.
- **Answer from the card.** "Your turn" cards take your answer, or Go ahead.
- **Allow or Deny on the board.** With the opt-in hooks on, "Needs your OK"
  cards show exactly what Claude wants to run, with Allow (a), Deny (d) and
  "Deny and tell it" (t). Vigil never allows anything by itself: if you
  don't answer within a minute, or Vigil is closed, Claude Code asks in its
  terminal as usual. Without the hooks, the card brings the terminal forward.
- **What changed.** Under each finished reply, and on Done and Your turn
  cards: the files changed with lines added and removed, and whether the
  tests passed. Click a file to see its changes. Read from the log, no
  model call.
- **The open chat.** Back to board, and Stop, Tell it, Allow and Deny for
  chats running in a terminal too. Chats Vigil runs get "Tell it now".
- **Keyboard first.** Arrows or j/k move, Enter opens, t tells it, s stops,
  f shows the terminal, Esc goes back, Ctrl+H toggles the board, Ctrl+N
  starts a chat. The focused card shows its keys.
- The chat list says each chat's state in a word and a mark, and how many
  need you. Chats you haven't read since Claude finished say "Your turn".
- "Less movement" in Aa turns off the board's motion.
- **Pictures.** Screenshots and images Claude reads or you paste show as
  thumbnails in the chat and on cards. Click one for a big view: arrows
  flip, o opens it in your viewer, Esc closes. Only local files, with size
  limits.
- **Project map.** The Map tab shows the project's folders as blocks sized
  by file count, with readable file names. Each working chat is a marker on
  the file it is on, and changed files show lines added and removed. One
  sentence on top says what is happening. Honours .gitignore and caps big
  repos.
- **Act from the map.** Pick a file with j/k or a click. t tells the chat
  to look at it, o opens it in your editor.
- **Replay.** r on the map replays a chat step by step on a timeline. The
  marker moves to each file, with the step's words and pictures. Space
  plays and pauses, ←/→ step, Esc goes back to live.
- **A calm first run.** The board says what Vigil is in two sentences, and
  offers the terminal-chat hooks as a clear, optional choice. With no chats
  yet, it says how to start one instead of showing an error.
- **Several chats at once.** "+ Several chats" (Ctrl+Shift+N) starts up to
  three chats in one project, each with its own task.

### Changed
- Needs you uses the Omarchy theme's yellow, beside a word and a shape.
- The message box loses A−/A+; Aa and Ctrl+= still change the text size.

### Fixed
- Replying to a chat that is open in a terminal no longer starts a second
  copy of it. Vigil never resumes such a chat. With terminal chats on, your
  words reach it at its next step; at its prompt, Send copies them and
  brings the terminal forward. With them off, the box says "This chat is
  open in a terminal. Answer there." with Show terminal (f). The box comes
  back when the terminal closes. (#14)
- Plain web addresses in replies are clickable links.
- In Git, the "Not staged yet" heading stays in view when its first file is
  selected.
- The keyboard-focus outline around a row is a soft hairline instead of a
  heavy frame.

## 0.2.0 (2026-12-02)

### Changed
- **A new look, "ink on bone".** Buttons are plain words, messages carry a
  mark instead of a box, and Work log, Git and Skills use hairline rows with
  one small diamond: filled for a new file or your own skill, open
  otherwise. Skills move from violet to bone; edited files from bright blue
  to the theme's ink.
- **Claude at work.** Its diamond inks a second square into an eight-point
  star, turns a notch and settles back. The line beside it prints in when
  the step changes and shows how long the reply has run.
- **Map.** Folders merge into bubbles when zoomed out. Only prompts that
  touched files are shown. A changed file's ring stays bright until it is
  committed. Recent work stands out, and a still paper grain sits behind it.
- Links in replies take the theme's accent, softened and underlined.

### Fixed
- Each chat runs on its own. A new chat no longer waits behind another or
  sends its message into the previous chat.
- The map no longer flickers while Claude works.
- Skill descriptions written as a YAML block (`description: >`) show their
  text instead of ">".

## 0.1.0 (2026-12-01)

First release: read every Claude Code chat on your machine, a Work log of
what changed and why, Git staging and commits, Skills, and sending
messages with your own `claude`.
