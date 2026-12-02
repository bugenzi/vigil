# Changelog

All notable changes to Vigil. Versions follow [Semantic Versioning](https://semver.org).

## Unreleased

### Fixed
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
