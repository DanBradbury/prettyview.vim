vim9script
# prettyview.vim - read markdown rendered, inside Vim
# Maintainer: Dan Bradbury
# License: MIT

if exists('g:loaded_prettyview')
  finish
endif
g:loaded_prettyview = 1

import autoload 'prettyview.vim'

# Toggle the current window between the markdown source and its rendering.
command! -bar PrettyView prettyview.Toggle()
# Open (or close) a live rendering in a split that follows your edits.
command! -bar PrettyViewSplit prettyview.Split()

nnoremap <silent> <Plug>(PrettyView) <ScriptCmd>prettyview.Toggle()<CR>
nnoremap <silent> <Plug>(PrettyViewSplit) <ScriptCmd>prettyview.Split()<CR>

# Only act once the autoload script is loaded (a preview has been opened).
def Loaded(): bool
  return exists('*prettyview#Refill')
enddef

augroup prettyview
  autocmd!
  autocmd ColorScheme * if Loaded() | prettyview.Highlights() | endif
  autocmd VimResized * if Loaded() | prettyview.OnResize() | endif
  if exists('##WinResized')
    autocmd WinResized * if Loaded() | prettyview.OnResize() | endif
  endif
augroup END
