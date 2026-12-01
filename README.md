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
- **Changes** run `git` in the chat's folder. Files Claude edited in this chat
  are marked "Claude". War Room never discards or resets your work.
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
| `Ctrl+1` / `Ctrl+2` | Chat / Changes |
| `Tab` | Next pane |
| `Ctrl+B` | Show or hide the chat list |
| `Ctrl+K` | Search chats |
| `Ctrl+L` | Write a message |
| `Enter` / `Shift+Enter` | Send / new line |
| `Ctrl+R` | Refresh |
| `Ctrl+=` / `Ctrl+-` | Bigger / smaller text |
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
