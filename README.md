# War Room

Your Claude Code chats beside the git diff they produce. Pick a chat and read
it live. Click a file Claude touched to see exactly which lines were removed
and added, and where. Click a line to open it in nvim, then stage and commit
without leaving the window.

![War Room](docs/screenshot.png)

Built to be easy on the eyes: large text with extra line spacing, adjustable
size, and changes that never rely on colour alone (every line has a − or +
mark, and counts are spelled out as "Removed" and "Added").

## How it works

- **Chats** come from Claude Code's own logs in `~/.claude/projects`, so every
  chat you start in a terminal shows up here and updates live.
- **Sending** a message runs your real `claude` in the chat's folder
  (`claude -p --resume <chat>`), with the same settings, `CLAUDE.md`, skills
  and MCP servers. Choose up front whether Claude may edit files or only plan.
  For anything that needs approvals, **Open in terminal** continues the same
  chat in the Claude Code CLI.
- **Graph** draws what Claude touched in this chat, like Obsidian's graph
  view: each prompt you wrote is a numbered square ("1", "2"…), each file
  Claude read or changed is a circle, coloured softly by folder (the legend
  names them). Lines say what happened, never by colour alone: dashed for
  read, thin for edited, thick for created; changed files wear a ring and new
  ones a "new" tag. The file Claude is working on pulses. Hover a dot to light
  it and its neighbours; click it for details: a file's path, how often it was
  read and edited, Claude's newest reason, and buttons to open it, find it in
  the chat, or see its changes in the Work log; a prompt's full text and the
  files it touched. Scroll to zoom, drag to move around, **Fit** to see it
  all, and **Big view** (`G`) to fill the window (`Esc` to come back).
- **Usage** sits in one quiet line above the chat: how full Claude's context
  is ("Context 62% full", exact numbers on hover), how many tokens the chat
  has used, and the model that answered last.
- **Model and effort** are picked under the message box and remembered:
  Effort is Default, Low, Medium, High, Extra high or Max (`--effort`).
- **Work log** shows what Claude did in this chat, read from the chat itself,
  so it works in any folder, git or not: Claude's plan as a checklist
  ("Done", "Now", "Next"), the file it is editing right now, and every file it
  changed. Click a file to read its story: each edit, the reason Claude gave
  just before it ("Why"), the lines removed and added, and any edit that
  failed. **Show in chat** jumps to that moment in the conversation. Clicking
  a file name in the chat opens it here too.
- **Git** runs `git` in the chat's folder. When that folder is not a
  repository but the files Claude edited are (a chat in `~/Work` editing
  `~/Work/app`), it uses theirs. Files Claude edited in this chat are marked
  "Claude". War Room never discards or resets your work.

  The switch at the top of the right side picks Graph, Work log or Git, and
  is remembered.
- **Editor** is the one picked with `omarchy default editor` (nvim otherwise).

## Use

```sh
warroom                 # newest chat
warroom ~/Work/project  # newest chat in that folder
```

Or open **War Room** from the app launcher (`Super + Space`).

| Key | Action |
| --- | --- |
| `?` | Show all shortcuts |
| `Ctrl+1` / `Ctrl+2` | Chat / Work log, Git or Map |
| `G` | Map big view (`Esc` to come back) |
| `Tab` | Next pane |
| `Ctrl+B` | Show or hide the chat list |
| `Ctrl+K` | Search chats |
| `Ctrl+L` | Write a message |
| `Enter` / `Shift+Enter` | Send / new line |
| `↑` / `↓` in the message box | Earlier messages you sent |
| `Esc` while Claude works | Stop Claude |
| `/` | Commands: `/new`, `/stop`, `/auto`, `/edits`, `/plan`, `/model opus`, `/effort high`, `/terminal`, `/help` (others go to Claude) |
| `@` | Mention a project file |
| `Ctrl+V` / drop a file | Send a picture or file along |
| `Ctrl+M` | Talk instead of typing (Superwhisper) |
| `Shift+Tab` | Change mode: Auto, Accept edits, Plan |
| `Ctrl+R` | Refresh |
| `Ctrl+=` / `Ctrl+-`, or **A− / A+** | Bigger / smaller text |
| `j` / `k`, `n` / `p`, `[` / `]` | Diff: line, hunk, file |
| `s` | Stage or unstage the file |
| `e` | Open the line in the editor |
| `Esc` | Close, or leave a text box |
| `Q` | Quit |

## Build

```sh
bin/build    # build/warroom
bin/test     # tests, offscreen
bin/install  # package and install, so it appears in the launcher
```

Needs Qt 6 (base, declarative, wayland), `git`, and Claude Code.
