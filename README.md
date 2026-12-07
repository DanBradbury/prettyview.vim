# prettyview.vim

Read markdown rendered, without leaving Vim. `:PrettyView` swaps the raw
markdown for a rendering: headings with rules, wrapped paragraphs, styled
emphasis, inline code pills, shaded code blocks with real syntax highlighting,
box-drawn tables that wrap to fit, bullets, task lists, quotes and GitHub
alerts. Link markup is hidden, and `<CR>` follows the link.

Written in Vim9 script, no external tools. Needs Vim 9.1 with `+textprop`.

## Install

Vundle:

```vim
Plugin 'DanBradbury/prettyview.vim'
```

Or, to try this checkout directly, put this before `call vundle#end()`:

```vim
set rtp+=~/Documents/GitHub/markdown-vim-preview
```

## Use

| Command | What it does |
| --- | --- |
| `:PrettyView` | Toggle the current window between source and rendering |
| `:PrettyViewSplit` | Live rendering in a split that follows edits and cursor |

In the rendering: `q` goes back, `<CR>`/`gx` follows a link (URLs open in the
browser, `#anchors` jump to the heading), `]]`/`[[` move between headings,
`R` re-renders.

```vim
nmap <leader>mp <Plug>(PrettyView)
nmap <leader>ms <Plug>(PrettyViewSplit)
```

See `:help prettyview` for options and highlight groups.

## Tests and lint

```sh
vim -Nu test/vimrc -c 'Vader! test/*.vader'
vinter plugin && vinter autoload/prettyview.vim && vinter autoload/prettyview/render.vim
```

Lint with [vinter](https://github.com/DanBradbury/vinter) 0.8.0 or newer.
