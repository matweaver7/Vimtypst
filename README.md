# vimtypst

vimtex's compile-and-view workflow, for [Typst](https://typst.app) in Neovim.

- **Compile on save.** Every write runs `typst compile` in the background. Errors and warnings
  go to the quickfix list. If you save again before a compile finishes, the old one is cancelled.
- **Open the PDF in a viewer of your choice**, by default in a tmux pane next to Neovim.

That's all it does. It doesn't touch highlighting, completion or diagnostics; use
[tinymist](https://github.com/Myriad-Dreamin/tinymist) for those. If you'd rather have a live
browser preview, see [typst-preview.nvim](https://github.com/chomosuke/typst-preview.nvim).

## Live reloading with pappy

vimtypst only writes the PDF. The viewer is responsible for reloading it. The default is
[pappy](https://github.com/matweaver7/pdf-pappy), a terminal PDF viewer for iTerm2, kitty and
Ghostty that was built to run inside tmux and reloads whenever the PDF changes. With the
defaults, `\lv` splits your tmux window, opens pappy on the PDF, and every save updates it.

Any viewer that watches the file works the same way (zathura, sioyek, Skim, …); see
[Viewer examples](#viewer-examples).

## Requirements

- Neovim 0.10+
- [`typst`](https://github.com/typst/typst) on your `PATH` (`brew install typst`)
- A PDF viewer, by default [pappy](https://github.com/matweaver7/pdf-pappy), and tmux if you
  want the viewer in a split

Run `:checkhealth vimtypst` to check your setup. If you lazy-load the plugin with
`ft = "typst"`, open a Typst file first.

## Installation

**lazy.nvim**

```lua
{
  "matweaver7/vimtypst",
  ft = "typst",
  opts = {},
}
```

**vim-plug**

```vim
Plug 'matweaver7/vimtypst'
```

Without lazy.nvim, either call `require("vimtypst").setup({ ... })` or set `vim.g.vimtypst = { ... }`
before opening a Typst file. Both are optional if the defaults suit you.

## Usage

| Mapping | Command | |
|---|---|---|
| `<localleader>ll` | `:TypstCompile` | Compile now |
| `<localleader>lv` | `:TypstView` | Open the PDF in the viewer (compiles first if there is no PDF yet) |

`<localleader>` is `\` by default, the same keys vimtex uses. The viewer is only opened once
per document: running `:TypstView` again while it is open does nothing. When you quit Neovim,
or close the last buffer belonging to the document, the viewer is closed too (set
`viewer.close_on_quit = false` to keep it open).

The PDF is written next to the main file, with the same name (`main.typ` → `main.pdf`).

### Multi-file projects

By default the file you're editing is compiled. If your project has a main file that
`#include`s the others, tell vimtypst about it, so saving any chapter recompiles the whole
document:

```lua
vim.g.vimtypst_main = "~/thesis/main.typ"  -- global
vim.b.vimtypst_main = "~/thesis/main.typ"  -- or per buffer
```

## Configuration

Defaults:

```lua
require("vimtypst").setup({
  compiler = {
    -- Executable to run. It must accept the typst CLI's `compile` arguments.
    cmd = "typst",
    -- Extra arguments, inserted after `compile` and before the input file.
    args = {},
  },
  -- Compile the main file every time a Typst buffer is written.
  compile_on_save = true,
  viewer = {
    -- Command that opens the PDF. "{pdf}" is replaced with the PDF's path.
    cmd = { "pappy", "{pdf}" },
    -- Open the viewer in a tmux pane next to Neovim instead of as a separate process.
    tmux = true,
    -- Arguments for `tmux split-window`: -d keeps focus in Neovim, -h splits side by side.
    tmux_split = { "-d", "-h" },
    -- Close the viewer when you quit Neovim or close the last buffer of the document.
    close_on_quit = true,
  },
  -- Set up <localleader>ll and <localleader>lv.
  mappings = true,
})
```

The compile command is:

```
<compiler.cmd> compile --diagnostic-format short <compiler.args...> <main.typ> <main.pdf>
```

For example, to use a different typst build and add a font directory:

```lua
compiler = {
  cmd = "/opt/typst-nightly/bin/typst",
  args = { "--font-path", "fonts" },
}
```

### Viewer examples

```lua
-- pappy in a tmux pane below Neovim, 40% of the height
viewer = { cmd = { "pappy", "{pdf}" }, tmux = true, tmux_split = { "-d", "-v", "-l", "40%" } }

-- zathura
viewer = { cmd = { "zathura", "{pdf}" }, tmux = false }

-- sioyek
viewer = { cmd = { "sioyek", "{pdf}" }, tmux = false }

-- Skim on macOS (enable "Check for file changes" in Skim's Sync preferences)
viewer = { cmd = { "open", "-a", "Skim", "{pdf}" }, tmux = false }
```

## License

[MIT](LICENSE)
