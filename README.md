# Desktop Mouse Nav

A small GNOME Shell extension for the mouse: on the empty desktop the middle button opens the overview and the Back and Forward buttons switch workspaces; in the overview the middle button switches to the app grid, and in the app grid Back and Forward turn the pages. Windows and games keep their own buttons.

## Requirements

- GNOME Shell 51 (Wayland)
- For the install commands: [`just`](https://github.com/casey/just), and, for `just install`, `curl`, `unzip` and `jq` (no GitHub account or `gh` needed)

## Install

Pick one:

- `just install`: the latest release (no build tools needed). `just install 0.1.1` installs a specific release. It verifies the checksum first, says "already installed" when nothing would change, and `--dry-run` shows what it would do.
- `just install --testing`: the latest testing build, a rolling prerelease that is replaced on every push to the `testing` branch once its checks pass. Meant for trying changes before they are released. Its version reads like `0.6.1.rc3`: the coming release plus a release candidate number that counts the changes merged since the last release. The release itself carries the plain `0.6.1`.
- `just install-local`: builds the zip from your working tree and unpacks it (needs `gnome-extensions`).

You can also download the zip from the Releases page and unpack it into `~/.local/share/gnome-shell/extensions/desktop-mouse-nav@redcodeworks.github.io/`.

On Wayland, log out and back in after the first install, then run `just enable`. `just uninstall` removes it again.

## Usage

There is nothing to configure. The extension does exactly this, and only with the plain button (no Shift, Ctrl, Alt or Super held):

| Where | Button | What happens |
|---|---|---|
| Empty desktop | Middle | Opens the overview |
| Empty desktop | Back / Forward | Previous / next workspace (no wrapping) |
| Overview | Middle | Switches to the app grid |
| Overview | Back / Forward | Previous / next workspace (no wrapping, the overview stays open) |
| App grid | Middle | Back to the overview |
| App grid | Back / Forward | Previous / next page (no wrapping) |

On an app icon the middle button keeps its stock meaning (open a new window), so the overview and app grid toggle works on empty space and on window previews.

Everything else is left to GNOME: left and right clicks (the desktop menu included), other buttons, the wheel, and any press over a window or the top bar. A press the extension uses is not passed on, so the Shell does not act on it as well.

Version 0.8.0 is a breaking change: the preferences window, the wheel rules, modifiers, the top bar rules and the other actions were removed to keep the extension small and stable. Rules saved by older versions are ignored and can be left in place. If you want those features, use version 0.7.0.

Written without a live GNOME session, so it has only been checked by tests that do not run the Shell; the project notes say what is still unverified.

## Contributing

Work happens on a branch (`feat/<topic>`, `fix/<topic>`) that goes by pull request into `testing`, and a pull request promotes `testing` to `main`. Maintainer notes are in `CLAUDE.md`. Run `just test` first; a weekly check (Mondays) tries the latest release against the next Fedora release and only warns. A new release needs a new `version-name` in `metadata.json` (digits and periods, for example `0.6.0`).

## License

GPL-2.0-or-later, see `LICENSE`.

## Credits

Written with the help of Claude (Anthropic). Built on GNOME Shell's extension API.

## Disclaimer

This is a personal project, written with Claude's help, so please excuse the slop. I only tested it on my own setup and will not actively maintain it beyond my own needs. If you find something valuable here, please fork it.
