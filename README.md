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

PrettyView calls these programs from your `PATH` as needed.

- **[ImageMagick 7](https://imagemagick.org/)** (`magick`) decodes and resizes
  images for Vim. Animated images show their first frame.
- **[resvg](https://github.com/linebender/resvg)** turns SVGs, including most
  badges, into PNGs before ImageMagick processes them. Without it, SVGs
  stay as captions.
- **[curl](https://curl.se/)** downloads remote images in the background
  when enabled. Local images work without it.

On macOS, curl is included. Install the other two with Homebrew.

```sh
brew install imagemagick resvg
```

Remote images are **off by default**. To enable them, list trusted hosts
in your vimrc. The list also covers subdomains and applies to redirects.

```vim
let g:prettyview_remote_images = ['github.com', 'img.shields.io']  " or 1 for any host
```

See `:help prettyview-images` for executable paths and sizing options.

## Tests and lint

The image tests use `magick`. SVG rendering tests run when `resvg` is installed.

```sh
vim -Nu test/vimrc -c 'Vader! test/*.vader'
vinter plugin && vinter autoload/prettyview.vim && vinter autoload/prettyview/render.vim && vinter autoload/prettyview/image.vim
```

Lint with [vinter](https://github.com/DanBradbury/vinter) 0.8.0 or newer.
