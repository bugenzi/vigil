<p align="center">
  <img src="docs/icon.png" width="96" alt="">
</p>

<h1 align="center">Vigil</h1>

<p align="center">
  <b>Keep calm watch over Claude Code.</b><br>
  Your chats, what Claude changed, and why, side by side.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2b3137?style=flat-square" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Omarchy-Arch%20%2B%20Hyprland-2b3137?style=flat-square" alt="Omarchy">
  <img src="https://img.shields.io/badge/Qt-6-2b3137?style=flat-square" alt="Qt 6">
  <img src="https://img.shields.io/badge/for-Claude%20Code-2b3137?style=flat-square" alt="For Claude Code">
</p>

<p align="center">
  <img src="docs/screenshot.png" alt="Vigil: a chat on the left, the work log with the reason for each edit on the right">
</p>

Claude Code works fast and says a lot. Vigil is the quiet window beside it:
read any chat, see every line Claude removed and added, read the reason it
gave for each edit, and commit, without hunting through a terminal.

It is built to be easy to read, including for people with dyslexia: large
text with roomy lines, a text size you can change, short plain labels, and
nothing that relies on colour alone. Every changed line has a − or +, and
every coloured tag has a word on it.

## What you get

<table>
<tr>
<td width="50%" valign="top">

### Why, not just what

The **Work log** lists every file Claude changed in this chat. Click one to
read its story: each edit, the reason Claude gave just before it, and the
lines removed and added. **Show in chat** jumps to that moment. Works in any
folder, git or not.

</td>
<td width="50%"><img src="docs/worklog.png" alt="Work log"></td>
</tr>
<tr>
<td width="50%"><img src="docs/git.png" alt="Git"></td>
<td width="50%" valign="top">

### What will be committed

The **Git** tab splits files into "Not staged yet" and "Ready to commit",
marks the ones Claude touched, and shows a line-by-line diff. Stage with `s`,
open a line in nvim with `e`, write a message and commit. Vigil never
discards or resets your work.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Your skills, in view

The **Skills** tab lists every skill Claude can use here, with the ones this
chat used on top. Skills you wrote are tinted violet and marked **yours**,
in the chat too, so you can tell your own tools from the built-in ones.

</td>
<td width="50%"><img src="docs/skills.png" alt="Skills"></td>
</tr>
<tr>
<td width="50%"><img src="docs/commands.png" alt="Commands"></td>
<td width="50%" valign="top">

### Feels like the CLI

Type `/` for commands, `@` to mention a file, `↑` for earlier messages, and
`Esc` to stop. Switch between Auto, Accept edits and Plan with `Shift+Tab`.
Keep typing while Claude works: messages wait their turn.

</td>
</tr>
</table>

### And also

- **Every chat, live.** Chats started in a terminal show up too, and helper
  agents are listed under the chat that started them.
- **Your real Claude Code.** Sending runs your own `claude` in the chat's
  folder, with your settings, `CLAUDE.md`, skills and MCP servers.
- **Copy anything.** Replies are rendered markdown you can select, and every
  code block has a **Copy** button.
- **Less noise.** Runs of commands, reads and searches fold into one line.
- **Pictures.** Paste with `Ctrl+V` or drop a file to send it along.
- **Usage at a glance.** How full Claude's context is, and which model answered.
- **Talk instead of typing** with Superwhisper (`Ctrl+M`).
- **Follows your Omarchy theme**, live, and fits a 14-inch laptop.

## Install

On Omarchy or Arch:

```sh
git clone https://github.com/bugenzi/vigil
cd vigil
bin/install
```

That builds Vigil, packages it and installs it, so it shows up in the app
launcher (`Super + Space`). It needs Qt 6 (`qt6-base`, `qt6-declarative`,
`qt6-wayland`), `git`, and Claude Code, signed in.

## Use

```sh
vigil                 # newest chat
vigil ~/Work/project  # newest chat in that folder
```

Press `?` in the app for every shortcut. The ones you'll use most:

| Key | Action |
| --- | --- |
| `Ctrl+L` | Write a message |
| `Enter` / `Shift+Enter` | Send / new line |
| `/` | Commands: `/new`, `/plan`, `/model opus`, `/effort high`, `/compact`, `/terminal`, your skills… |
| `@` | Mention a project file |
| `Esc` while Claude works | Stop Claude |
| `Shift+Tab` | Auto, Accept edits or Plan |
| `Ctrl+K` | Search chats |
| `Ctrl+B` | Show or hide the chat list |
| `Ctrl+=` / `Ctrl+-` | Bigger / smaller text |
| `j` / `k`, `n` / `p`, `[` / `]` | Diff: line, hunk, file |
| `s` / `e` | Stage the file / open the line in the editor |

## Privacy

Vigil reads Claude Code's logs in `~/.claude/projects` and runs `git` and
`claude` on your machine. It sends nothing anywhere itself. Pictures you
paste are saved to `~/.cache/vigil/images` so Claude can read them.

## Develop

```sh
bin/build    # build/vigil
bin/test     # tests, offscreen
```

C++17 and Qt Quick, built with qmake6 into one binary, the same way as
Omarchy's own apps. Issues and pull requests are welcome; see
[CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

Theme watching, the translator and the build scripts follow Omacut and
Monologue by David Heinemeier Hansson (MIT). Vigil is an independent project,
not made by or affiliated with Anthropic.

## License

[MIT](LICENSE)
