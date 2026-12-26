# Agents History

[![Test](https://github.com/sgruendel/omarchy-agents-history/actions/workflows/test.yaml/badge.svg)](https://github.com/sgruendel/omarchy-agents-history/actions/workflows/test.yaml)

![Agents History panel listing recent agent sessions under the Omarchy bar](preview.png)

An [Omarchy](https://omarchy.org) bar plugin to search, read, and resume past coding agent sessions: Claude Code, Codex,
Pi, and OMP in one list.

The plugin's QML panel runs inside the Omarchy shell and follows your theme. A separate Python process lists recent
sessions and calls [claude-history](https://github.com/raine/claude-history) to search and read transcripts.

## Install

```bash
omarchy plugin add https://github.com/sgruendel/omarchy-agents-history.git
omarchy bar put sgruendel.agents-history --section tray
```

The icon sits in the tray's drawer: hover over the tray at the right of the bar to see it. To keep it always in view,
drag it onto the bar, or run `omarchy bar move sgruendel.agents-history --section right`.

The list of recent sessions works right away. Searching and reading need claude-history: the panel offers to install it
when it is missing. That runs `bin/setup` in a terminal, which downloads claude-history 0.1.83 from its GitHub release,
checks it against a fixed checksum, and puts the program in `~/.local/bin`. The prebuilt program is x86_64 only; on ARM,
build it with `cargo install claude-history --version 0.1.83 --locked`.

## Use

Click the icon, or bind a key to `omarchy-shell shell toggle sgruendel.agents-history`.

| Key | In the list | In a transcript |
| --- | --- | --- |
| Type | Search every transcript | |
| Up / Down, Page Up / Page Down | Move | Scroll |
| Left / Right | All folders, or only the folder of the terminal in use | |
| Enter | Read | Resume |
| Ctrl+Enter | Resume | Resume |
| Esc | Clear the search, then close | Back to the list |

The folder comes from the focused terminal window, or from the focused pane in [Herdr](https://herdr.dev). Its subfolders
count too, except below your home folder. The button beside the search shows which folder it is.

Resuming opens the agent in a terminal window, in the folder the session ran in. A search opens the transcript at the
message it found. Point at a message to copy it.

Claude and Codex sessions started in [T3 Code](https://t3.codes) are listed too; resuming them opens a terminal.

The panel's width and height are settings of the bar widget.

## What it reads

By default, the plugin reads session files in `~/.claude/projects`, `~/.codex/sessions`, `~/.codex/archived_sessions`,
`~/.pi/agent/sessions`, and `~/.omp/agent/sessions`, along with Codex's `~/.codex/state_*.sqlite` database.
It leaves these files unchanged. claude-history keeps its index in `~/.cache/claude-history`.

Searches and transcript reads run locally. The plugin doesn't poll for new sessions while the panel is closed,
but pending requests can finish after you close it. Choosing **Install** downloads claude-history from GitHub.

## Remove

```bash
omarchy plugin remove sgruendel.agents-history
rm -rf ~/.cache/claude-history
rm -f ~/.local/bin/claude-history
```

The last two commands are optional: they remove claude-history's index and the program itself.
Skip them if you also use claude-history on its own.

## Development

```bash
test/history-test.py
test/panel-test.py
shellcheck bin/setup
```

`test/panel-test.py` runs the QML against stand-ins for Quickshell and Omarchy in `test/qml/imports`. It needs Qt 6's
`qmltestrunner`, and skips those tests without it.

## License

[MIT](LICENSE)
