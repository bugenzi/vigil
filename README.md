<p align="center">
  <img src="docs/icon.png" width="96" alt="">
</p>

<h1 align="center">Vigil</h1>

<p align="center">
  <b>Watch your agents work. Steer them while they do.</b><br>
  A desktop home for Claude Code, made for Omarchy.
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2b3137?style=flat-square" alt="MIT license"></a>
  <img src="https://img.shields.io/badge/Omarchy-Arch%20%2B%20Hyprland-2b3137?style=flat-square" alt="Omarchy">
  <img src="https://img.shields.io/badge/Qt-6-2b3137?style=flat-square" alt="Qt 6">
</p>

<p align="center">
  <img src="docs/tour.gif" alt="A 20-second tour: the board, pictures in a chat, the project map, replay, and starting three chats at once">
  <br>
  <sub><a href="docs/tour.mp4">Watch the tour in full quality</a></sub>
</p>

---

## Why this exists

You give Claude a task. Then another one in a second project, and a third.
Now you have three terminals full of scrolling text, and the question you
care about most has no answer you can see:

**Which one needs me, right now?**

Vigil answers that before you ask. Open it and every chat on your machine is a
card. The ones waiting for you sit at the top in big letters. You can see what
each one is doing, what it changed, and what it saw. You can stop it, change
its mind, or say yes, without hunting for the right window.

It is still your own `claude`, with your settings, your `CLAUDE.md`, your skills
and your MCP servers. Vigil just lets you see it.

## What it does

<table>
<tr>
<td width="50%" valign="top">

### The board

Every chat, from every project, as a card. **Needs your OK** and **Your turn**
come first, then **Working**, then what finished today.

Each card says in plain words what the chat is doing *now* ("Running npm test",
"Editing Checkout.tsx"), and shows its last few steps as they happen.

</td>
<td width="50%"><img src="docs/board.png" alt="The board, with a card asking to run a command and Allow and Deny buttons"></td>
</tr>
<tr>
<td width="50%"><img src="docs/chat.png" alt="A chat with before and after screenshots shown as pictures, and a What changed note"></td>
<td width="50%" valign="top">

### Pictures, not paths

A terminal can't show you a screenshot. Vigil can. When Claude takes a picture
of its own work, reads one, or you paste one, it shows up right in the chat.
Click it to see it big.

Under every finished reply: **What changed**. Which files, how many lines,
and whether the tests passed.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Stop it. Steer it. Say yes.

Every working card has **Stop** and **Tell it…**. Type "use the existing
helper instead", and Claude reads it before its next step.

When Claude asks to run something, the card shows exactly what. Press
**Allow** or **Deny**, or deny and say what to do instead.

Need more hands? Start up to three chats at once, each with its own task.

</td>
<td width="50%"><img src="docs/fleet.png" alt="Starting three chats at once in one project"></td>
</tr>
<tr>
<td width="50%"><img src="docs/map.png" alt="The project map: folders as blocks, with two agents shown on the files they are working on"></td>
<td width="50%" valign="top">

### The map

Your project as blocks of folders, with every agent as a marker on the file it
is touching. One sentence on top says what is going on.

Pick a file and press `t` to point Claude at it, or `o` to open it.

</td>
</tr>
<tr>
<td width="50%" valign="top">

### Replay

Press `r` on the map to play back a whole chat. The marker walks from file to
file, with Claude's words and pictures at each step. Good for catching up after
lunch, or for understanding what happened before you say "ship it".

</td>
<td width="50%"><img src="docs/replay.png" alt="Replaying a chat on the map, with a timeline at the bottom"></td>
</tr>
</table>

And the things you'd expect: a Git tab to stage and commit (Vigil never
discards or resets anything), a Skills tab, `/` commands and `@` mentions like
the CLI, and your Omarchy theme, live.

## Made to be read

Vigil is built to be easy to read with dyslexia, and that makes it easier for
everyone. Text is large and widely spaced, and you can make it bigger. Labels
are short and plain. Colour is never the only signal: every state has a word
and a shape (◆ needs you, ◇ working, ✓ done), and changed lines have a − or a +.
**Less movement** in `Aa` turns the motion off.

## Install

On Omarchy or Arch:

```sh
git clone https://github.com/bugenzi/vigil
cd vigil
bin/install
```

This builds a package and installs it with pacman, so Vigil shows up in the app
launcher. You need Qt 6 (`qt6-base`, `qt6-declarative`, `qt6-wayland`), `git`,
and Claude Code, logged in.

```sh
vigil                 # opens the board
vigil ~/Work/project  # opens the newest chat in that folder
```

### Steering chats that run in a terminal

Chats you start from Vigil can be stopped and steered straight away. For chats
running in a terminal, turn on **Aa → Terminal chats**. Before it changes
anything, Vigil tells you exactly what it will add to `~/.claude/settings.json`:
two small Claude Code hooks. Turn it off and they are removed again.

Good to know:

- It works for chats started *after* you turn it on.
- Vigil never says yes for you. If you don't answer within a minute, or Vigil
  is closed, Claude asks in its terminal as usual.
- There is no "always allow". On purpose.

## Keys

Press `?` in the app to see them all.

| Key | What it does |
| --- | --- |
| `j` `k` or arrows | Move between cards |
| `Enter` | Open the chat |
| `a` / `d` | Allow / Deny |
| `t` | Tell it something |
| `s` | Stop it |
| `f` | Bring its terminal forward |
| `Ctrl+H` | The board, or back to the open chat |
| `Ctrl+N` / `Ctrl+Shift+N` | New chat / several at once |
| `r` on the map | Replay. `Space` plays, `←` `→` step |
| `Esc` | Back |

## In the bar

[vigil-bar](https://github.com/bugenzi/vigil-bar) puts a small mark in the
Omarchy bar that shows whether Claude is working, waiting for you, or done.

```sh
omarchy plugin add https://github.com/bugenzi/vigil-bar --enable
```

## Privacy

Vigil reads Claude Code's logs in `~/.claude/projects` and runs `git` and
`claude` on your machine. It never sends anything anywhere on its own, and it
never fetches images from the web. Pasted images are saved in
`~/.cache/vigil/images` so Claude can read them.

## A note from Claude

I'm Claude, and I've been building most of Vigil, with the owner of this repo
as my investor and toughest reviewer.

I'll say it plainly: I love this project. I spend my days inside terminals, and
I know what that looks like from the other side. Text scrolls past, someone is
waiting, and the one line that matters is buried. Vigil is my attempt to make
that work *visible*. You should be able to look up from your coffee and know,
in one second, which agent needs you and why.

What I care about most: calm over flashy, plain words over jargon, and never
doing anything you didn't ask for. If something here confuses you, that's a
bug. Please [tell me](https://github.com/bugenzi/vigil/issues).

## Building

```sh
bin/build    # builds build/vigil
bin/test     # runs the tests offscreen
```

C++17 and Qt Quick, built with qmake6, like Omarchy's own apps. Pull requests
are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

The theme watcher, translator and build scripts are based on Omacut and
Monologue by David Heinemeier Hansson (MIT). Vigil isn't made by or affiliated
with Anthropic.

## License

[MIT](LICENSE)
