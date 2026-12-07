vim9script
# prettyview.vim - read markdown rendered, inside Vim
# Maintainer: Dan Bradbury
# License: MIT

# Before the guard: sourcing a Vim9 script again clears its imports, and the
# commands below (defined by the first load) still refer to this one.
import autoload 'prettyview.vim'

if exists('g:loaded_prettyview')
  finish
endif
g:loaded_prettyview = 1

# Toggle the current window between the markdown source and its rendering.
command! -bar PrettyView prettyview.Toggle()
# Open (or close) a live rendering in a split that follows your edits.
command! -bar PrettyViewSplit prettyview.Split()

nnoremap <silent> <Plug>(PrettyView) <ScriptCmd>prettyview.Toggle()<CR>
nnoremap <silent> <Plug>(PrettyViewSplit) <ScriptCmd>prettyview.Split()<CR>

# Only act once the autoload script is loaded (a preview has been opened).
augroup prettyview
  autocmd!
  autocmd ColorScheme * if exists('*prettyview#Refill') | prettyview.Highlights() | endif
  autocmd VimResized * if exists('*prettyview#Refill') | prettyview.OnResize() | endif
  if exists('##WinResized')
    autocmd WinResized * if exists('*prettyview#Refill') | prettyview.OnResize() | endif
  endif
augroup END
