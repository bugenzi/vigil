<p align="center">
  <img src="docs/icon.png" width="96" alt="">
</p>

<h1 align="center">Vigil</h1>

<p align="center">
  A desktop app for reading Claude Code chats and the changes they make.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2b3137?style=flat-square" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Omarchy-Arch%20%2B%20Hyprland-2b3137?style=flat-square" alt="Omarchy">
  <img src="https://img.shields.io/badge/Qt-6-2b3137?style=flat-square" alt="Qt 6">
</p>

<p align="center">
  <img src="docs/screenshot.png" alt="A chat on the left, and on the right the list of files Claude changed, with the reason for one edit">
</p>

I use Claude Code all day, and in the terminal it was hard to keep track of
which files it changed and why. Vigil shows the chat on one side and the
changes on the other. You can still send messages from it.

It's made to be easy to read with dyslexia: the text is large, the line
spacing is wide, and you can change the size. Colour is never the only signal: changed lines have a − or
a +, and coloured tags have a word on them.

## The board

Vigil opens on a board with every Claude Code chat on your machine as a
card. Chats that need you come first, then the ones working, then the last
day. Each card says, in big words, whether it needs you, is working, or is
done, what it is doing right now, and its last few steps.

From a card you can:

- **Tell it** something (`t`): answer a finished chat, or change the course
  of a working one.
- **Stop** it (`s`).
- **Show its terminal** (`f`), when it waits for your OK there.
- **Open** the whole chat (`Enter`), with its work log and git.

Chats Vigil started stop at once. To stop and steer chats running in a
terminal, turn on **Aa → Terminal chats**. That adds one Claude Code hook
to `~/.claude/settings.json` (a backup is kept). Before each step, the hook
checks if you pressed Stop or gave a new direction. Turn it off to remove
it. It works for chats started after you turn it on.

## Features

<table>
<tr>
<td width="50%" valign="top">

### Work log

Lists the files Claude changed in the open chat. Click one to see each edit,
the lines removed and added, and what Claude wrote just before making it.
**Show in chat** scrolls the chat to that point. Doesn't need git.

</td>
<td width="50%"><img src="docs/worklog.png" alt="Work log"></td>
</tr>
<tr>
<td width="50%"><img src="docs/git.png" alt="Git"></td>
<td width="50%" valign="top">

### Git

Staged and unstaged files, with a diff for each. Files Claude edited are
marked. `s` stages, `e` opens the line in your editor, and you can commit
from the box at the bottom. Vigil never discards or resets anything.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Skills

The skills Claude can use in this folder, and which ones the chat used.
Skills you wrote carry a filled diamond and the word "yours". Click one to open
its `SKILL.md`.

</td>
<td width="50%"><img src="docs/skills.png" alt="Skills"></td>
</tr>
<tr>
<td width="50%"><img src="docs/commands.png" alt="Commands"></td>
<td width="50%" valign="top">

### Same keys as the CLI

`/` for commands, `@` to mention a file, `↑` for earlier messages, `Esc` to
stop, `Shift+Tab` to switch between Auto, Accept edits and Plan. You can send
more messages while Claude is working; they're queued.

</td>
</tr>
</table>

Also:

- Shows every Claude Code chat on the machine, including ones started in a
  terminal. Subagents are listed under the chat that started them.
- Sending a message runs your own `claude` in the chat's folder, so your
  settings, `CLAUDE.md`, skills and MCP servers all apply.
- Replies are rendered markdown you can select. Code blocks have a Copy button.
- Three or more commands, reads or searches in a row fold into one line.
- Paste an image with `Ctrl+V`, or drop a file onto the message box.
- Shows how full the context is and which model answered.
- A Map tab draws your prompts and the files they touched. Zoomed out, each
  folder is one bubble ("src · 5 files, 4 changed"); click it to zoom in.
  Zoomed in, every file is named.
- Voice input through Superwhisper (`Ctrl+M`), if you have it.
- Uses your Omarchy theme and updates when you change it.

## Install

On Omarchy or Arch:

```sh
git clone https://github.com/bugenzi/vigil
cd vigil
bin/install
```

This builds a package and installs it with pacman, so Vigil shows up in the
app launcher. You need Qt 6 (`qt6-base`, `qt6-declarative`, `qt6-wayland`),
`git`, and Claude Code, logged in.

## Use

```sh
vigil                 # opens the board
vigil ~/Work/project  # opens the newest chat in that folder
```

`?` shows all shortcuts. The main ones:

| Key | Action |
| --- | --- |
| `Ctrl+H` | The board, or back to the open chat |
| `Ctrl+N` | New chat |
| `Ctrl+L` | Focus the message box |
| `Enter` / `Shift+Enter` | Send / new line |
| `/` | Commands: `/new`, `/plan`, `/model opus`, `/effort high`, `/compact`, `/terminal`, and your skills |
| `@` | Mention a file |
| `Esc` | Stop Claude |
| `Shift+Tab` | Auto, Accept edits or Plan |
| `Ctrl+K` | Search chats |
| `Ctrl+B` | Hide the chat list |
| `Ctrl+=` / `Ctrl+-` | Text size |
| `j` / `k`, `n` / `p`, `[` / `]` | Next line, hunk, file in a diff |
| `s` / `e` | Stage a file / open the line in the editor |

## In the bar

[vigil-bar](https://github.com/bugenzi/vigil-bar) puts a small mark in the
Omarchy bar that shows whether Claude is working, waiting for you, or done.
Click it to open the chat in Vigil.

```sh
omarchy plugin add https://github.com/bugenzi/vigil-bar --enable
```

## Privacy

Vigil reads Claude Code's logs in `~/.claude/projects` and runs `git` and
`claude` locally. It doesn't send anything anywhere on its own. Pasted images
are saved in `~/.cache/vigil/images` so Claude can read them.

## Building

```sh
bin/build    # builds build/vigil
bin/test     # runs the tests offscreen
```

C++17 and Qt Quick, built with qmake6, like Omarchy's own apps. Issues and
pull requests are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

The theme watcher, translator and build scripts are based on Omacut and
Monologue by David Heinemeier Hansson (MIT). Vigil isn't made by or affiliated
with Anthropic.

## License

[MIT](LICENSE)
