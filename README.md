# Vigil

A calm desktop window for [Claude Code](https://claude.com/claude-code).
Read your chats, see what Claude changed and why, and commit, all side by
side. Made for [Omarchy](https://omarchy.org), and fine on a 14-inch laptop.

![Vigil](docs/screenshot.png)

Built to be easy to read, including for people with dyslexia: large text with
roomy lines, text size you can change, short plain labels, and changes that
never rely on colour alone (every line has a − or +, and counts are spelled
out as "Removed" and "Added").

## What it does

- **Chats.** Every Claude Code chat on your machine, newest first, updating
  live. Chats started in a terminal show up too. Helper agents a chat starts
  are listed under it, and you can open any of them.
- **Talk to Claude.** Sending runs your own `claude` in the chat's folder,
  with your settings, `CLAUDE.md`, skills and MCP servers. Pick the mode
  (Auto, Accept edits, Plan), model and effort under the message box. You can
  keep typing while Claude works; messages wait their turn.
- **Replies you can copy.** Markdown is rendered, text can be selected, and
  every code block has a **Copy** button.
- **Quiet steps fold away.** Runs of commands, reads and searches fold into
  one line, so the answer stays in view. File edits always show.
- **Work log.** Every file Claude changed in this chat, with the reason it
  gave just before each edit, the lines removed and added, and Claude's
  to-do list. Works in any folder, git or not.
- **Git.** What will be committed, with a line-by-line diff. Stage, unstage
  and commit without leaving the window. Vigil never discards or resets
  your work.
- **Open in your editor.** Click a file or a diff line to open it there, at
  that line (nvim by default, or whatever `omarchy default editor` says).
- **Skills.** Every skill Claude can use here, grouped as this project's,
  yours, Anthropic's and plugins', with the ones this chat used on top.
  Skills you wrote are tinted violet and marked "yours", in the chat too.
  Click one to open its `SKILL.md`, or a used one to jump to it in the chat.
- **Map** (optional tab). A graph of your prompts and the files they touched.
- **Usage.** How full Claude's context is, how many messages you sent, and
  which model answered.
- **Follows your Omarchy theme**, live.

## Install

On Arch or Omarchy:

```sh
git clone https://github.com/bugenzi/vigil
cd vigil
bin/install   # builds, packages and installs, so it shows in the app launcher
```

Needs Qt 6 (`qt6-base`, `qt6-declarative`, `qt6-wayland`), `git`, and Claude
Code signed in. Optional: Superwhisper for the **Talk** button.

## Use

Open **Vigil** from the app launcher (`Super + Space`), or:

```sh
vigil                 # newest chat
vigil ~/Work/project  # newest chat in that folder
```

| Key | Action |
| --- | --- |
| `?` | Show all shortcuts |
| `Ctrl+L` | Write a message |
| `Enter` / `Shift+Enter` | Send / new line |
| `↑` / `↓` in the message box | Earlier messages you sent |
| `/` | Commands, with a menu (see below) |
| `@` | Mention a project file |
| `Ctrl+V` / drop a file | Send a picture or file along |
| `Esc` while Claude works | Stop Claude |
| `Shift+Tab` | Change mode: Auto, Accept edits, Plan |
| `Ctrl+M` | Talk instead of typing (Superwhisper) |
| `Ctrl+1` / `Ctrl+2` | Chat / right side |
| `Tab` | Next pane |
| `Ctrl+B` | Show or hide the chat list |
| `Ctrl+K` | Search chats |
| `Ctrl+=` / `Ctrl+-`, or **A− / A+** | Bigger / smaller text |
| `j` / `k`, `n` / `p`, `[` / `]` | Diff: line, hunk, file |
| `s` | Stage or unstage the file |
| `e` | Open the line in the editor |
| `G` | Map big view |
| `Ctrl+R` | Refresh |
| `Q` | Quit |

**Commands:** `/new`, `/stop`, `/auto`, `/edits`, `/plan`, `/model opus`,
`/effort high`, `/terminal` (continue in the Claude Code CLI), `/help`, and
`/compact`. Your own commands and skills from `.claude/commands` and
`.claude/skills` show up in the same menu.

## Privacy

Vigil reads Claude Code's logs in `~/.claude/projects` and runs `git` and
`claude` on your machine. It sends nothing anywhere itself. Pictures you paste
are saved to `~/.cache/vigil/images` so Claude can read them.

## Develop

```sh
bin/build    # build/vigil
bin/test     # tests, offscreen
```

C++17 and Qt Quick, built with qmake6, the same way as Omarchy's own apps.

## Credits

Theme watching, the translator and the build scripts follow Omacut and
Monologue by David Heinemeier Hansson (MIT). Vigil is not made by Anthropic.

## License

[MIT](LICENSE)
