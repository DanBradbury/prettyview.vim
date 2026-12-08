<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.svg">
  <img src="assets/logo-light.svg" alt="prettyview.vim" width="320">
</picture>

**Read your markdown rendered, without leaving Vim.**

[![Vim 9.1+](https://img.shields.io/badge/Vim-9.1%2B-019733?logo=vim&logoColor=white)](https://www.vim.org)
[![License](https://img.shields.io/github/license/DanBradbury/prettyview.vim)](LICENSE)

<img src="doc/preview.png" alt="A README in Vim, with its markdown source on the left and the PrettyView rendering on the right" width="800">

[Install](#install) · [Use](#use) · [Images](#images-experimental) · [Docs](doc/prettyview.txt)

</div>

`:PrettyView` swaps the raw markdown for a rendering: headings with rules,
wrapped paragraphs, styled emphasis, inline code pills, shaded code blocks with
real syntax highlighting, box-drawn tables that wrap to fit, bullets, task
lists, quotes and GitHub alerts. Link markup is hidden, and `<CR>` follows the
link.

Written in Vim9 script. Needs Vim 9.1 with `+textprop`. The rendering itself
uses no external tools; only the optional [images](#images-experimental) do.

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

## Images (experimental)

On a Vim with image popups (9.2.0612 or later built with `+image`; check with
`:echo has('image')`), images that stand on their own in a paragraph, such as
screenshots, logos and badges, are drawn in popups in place of their alt text,
side by side like GitHub lays out a row of badges. Elsewhere, or when an image
cannot be shown, they appear as `[image: alt text]`.

> [!IMPORTANT]
> Images rely on external programs, which the plugin runs for you:
>
> - **Python 3 with [Pillow](https://pypi.org/project/pillow/)**
>   (`pip install Pillow`) decodes PNG, JPEG, GIF and other bitmap formats
>   (`tools/decode_image.py`).
> - **[resvg](https://github.com/linebender/resvg)** rasterizes **SVG**
>   images, which includes most badges. Install it with
>   `winget install linebender.resvg`, `brew install resvg` or
>   `cargo install resvg`. Without resvg, SVGs stay as captions.
> - **Remote images** (http/https) are downloaded with Python only from hosts
>   you trust. This is off by default, so opening a markdown file makes no
>   network requests until you opt in:
>
>   ```vim
>   let g:prettyview_remote_images = ['github.com', 'img.shields.io']  " or 1 for any host
>   ```

See `:help prettyview-images` for the other options (`g:prettyview_resvg`,
`g:prettyview_python`, `g:prettyview_image_max_rows`, ...).

## Tests and lint

```sh
vim -Nu test/vimrc -c 'Vader! test/*.vader'
vinter plugin && vinter autoload/prettyview.vim && vinter autoload/prettyview/render.vim && vinter autoload/prettyview/image.vim
```

Lint with [vinter](https://github.com/DanBradbury/vinter) 0.8.0 or newer.
