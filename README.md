# maki-difft

A [maki](https://maki.sh) plugin that shows `git diff` with
[difftastic](https://difftastic.wilfred.me.uk/) (`difft`). difft compares the
syntax trees of each file, so a moved or reformatted line does not show as a
change.

It has two parts:

- A panel docked on the right of the chat. It shows the files that
  `git status` reports as changed, and below them `git diff` in the
  one-column layout of difft. The panel width is a percent of the terminal
  width. Long lines wrap to the panel width.
- The `/diff` command. It shows `git diff` in the two-column layout of difft,
  in a float that covers 90% of the screen.

![The diff panel on the right of the maki chat](assets/panel.png)

![The /diff float with the two-column layout of difft](assets/diff.png)

Both show what `git diff` shows: the changes to tracked files that are not
staged. The panel lists untracked and staged files, but the diff below the
list does not include them.

## Requirements

- maki 0.7.4 or later.
- `git` and `difft` on `PATH`.

## Install

Add this to `~/.config/maki/init.lua`:

```lua
maki.pack.add({ "https://github.com/wc0x2b/maki-difft" })
```

Start the maki TUI one time to approve the install and the `run` permission.
The plugin uses `run` to start `git`, and `git` starts `difft`.

To install without network access, copy the `plugin.toml` file and the
`plugin` and `lua` directories to
`~/.local/share/maki/site/pack/<group>/start/maki-difft/`. maki loads a
package that you copy there with the permissions in its `plugin.toml`, and it
does not ask you to approve them.

## Keys

The panel does not take the focus, so the chat input keeps its keys. The
panel takes only these keys, which maki does not use:

| Key | Action |
|---|---|
| Alt+Down, Alt+Up | Scroll the panel one line |
| Alt+PageDown, Alt+PageUp | Scroll the panel one page |

In the `/diff` float:

| Key | Action |
|---|---|
| `j`, `k`, Down, Up | Scroll one line |
| Space, PageDown, PageUp, Ctrl+F, Ctrl+B | Scroll one page |
| Ctrl+D, Ctrl+U | Scroll half a page |
| `g`, `G`, Home, End | Go to the first or last line |
| `q`, Esc | Close the float |

`/sidebar` hides the panel, or shows it again.

## Configuration

Set the options under `plugins["maki-difft"]` in `maki.setup`:

```lua
maki.setup({
  plugins = {
    ["maki-difft"] = { width_percent = 50, min_chat = 80 },
  },
})
```

| Option | Default | Description |
|---|---|---|
| `width_percent` | `45` | Width of the panel, in percent of the terminal width. At least 10. |
| `min_chat` | `80` | Columns that the chat keeps. The panel hides when the chat gets fewer. At least 20. |

With the defaults, the panel shows at 144 terminal columns or more.

## When the panel updates

The panel runs `git` when a turn ends, when a tool starts, when the session
status or directory changes, and when the terminal size changes. maki sends
no resize event to a plugin, so the panel checks the size each second. difft
runs only when the plain diff or the panel width changed since the last run.
An edit that you make outside maki shows after the next of these events.

## Tests

The tests run on LuaJIT, as maki does:

```sh
just quick-test
```

## License

Licensed under either of [Apache License, Version 2.0](LICENSE-APACHE) or
[MIT license](LICENSE-MIT), at your option.

Unless you explicitly state otherwise, any contribution intentionally
submitted for inclusion in this work by you, as defined in the Apache-2.0
license, shall be dual licensed as above, without any additional terms or
conditions.
