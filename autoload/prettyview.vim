vim9script
# autoload/prettyview.vim - show a markdown buffer rendered in Vim

import autoload 'prettyview/render.vim'
import autoload 'prettyview/image.vim'

# prop type -> [highlight group, priority]
const TYPES: dict<list<any>> = {
  h1: ['PrettyViewH1', 5], h2: ['PrettyViewH2', 5], h3: ['PrettyViewH3', 5],
  h4: ['PrettyViewH4', 5], h5: ['PrettyViewH5', 5], h6: ['PrettyViewH6', 5],
  rule: ['PrettyViewRule', 5],
  bold: ['PrettyViewBold', 20], italic: ['PrettyViewItalic', 20],
  bolditalic: ['PrettyViewBoldItalic', 20], strike: ['PrettyViewStrike', 20],
  code: ['PrettyViewCode', 25], link: ['PrettyViewLink', 15],
  image: ['PrettyViewImage', 16], footnote: ['PrettyViewFootnote', 15],
  codeblock: ['PrettyViewCodeBlock', 1], codelang: ['PrettyViewCodeLang', 2],
  quote: ['PrettyViewQuote', 3], quotebar: ['PrettyViewQuoteBar', 3],
  alert_note: ['PrettyViewNote', 4], alert_tip: ['PrettyViewTip', 4],
  alert_important: ['PrettyViewImportant', 4],
  alert_warning: ['PrettyViewWarning', 4], alert_caution: ['PrettyViewCaution', 4],
  bullet: ['PrettyViewBullet', 10], taskdone: ['PrettyViewTaskDone', 10],
  tasktodo: ['PrettyViewTaskTodo', 10], th: ['PrettyViewTableHeader', 6],
}

const LANG_ALIAS: dict<string> = {
  js: 'javascript', jsx: 'javascript', mjs: 'javascript', node: 'javascript',
  ts: 'typescript', tsx: 'typescriptreact', py: 'python', python3: 'python',
  rb: 'ruby', sh: 'sh', bash: 'sh', shell: 'sh', zsh: 'zsh', console: 'sh',
  shellsession: 'sh', ps: 'ps1', ps1: 'ps1', powershell: 'ps1', pwsh: 'ps1',
  yml: 'yaml', rs: 'rust', golang: 'go', 'c++': 'cpp', cs: 'cs', csharp: 'cs',
  md: 'markdown', viml: 'vim', vimscript: 'vim', dockerfile: 'dockerfile',
  jsonc: 'json', json5: 'json', htm: 'html', xml: 'xml', kt: 'kotlin',
  bat: 'dosbatch', cmd: 'dosbatch', batch: 'dosbatch', tf: 'terraform',
  patch: 'diff', make: 'make', makefile: 'make', ini: 'dosini', text: '',
  txt: '', plaintext: '', plain: '',
}

# window-local options saved before an in-place preview and restored after
const WOPTS: list<string> = ['number', 'relativenumber', 'list', 'wrap', 'spell', 'signcolumn',
  'foldcolumn', 'colorcolumn', 'conceallevel', 'foldenable', 'cursorcolumn']

var types_ready: bool = false
var refresh_timer: number = -1

# ---------------------------------------------------------------------------
# Highlights

# [gui colour, cterm colour] of `what` ('fg' or 'bg') in group
def Color(group: string, what: string): list<string>
  var id: number = synIDtrans(hlID(group))
  return [synIDattr(id, what .. '#', 'gui'), synIDattr(id, what, 'cterm')]
enddef

def Blend(from: string, to: string, amount: float): string
  var x: list<number> = mapnew([from[1 : 2], from[3 : 4], from[5 : 6]], (_, v) => str2nr(v, 16))
  var y: list<number> = mapnew([to[1 : 2], to[3 : 4], to[5 : 6]], (_, v) => str2nr(v, 16))
  var c: list<number> = mapnew(range(3), (i, _) => float2nr(x[i] + (y[i] - x[i]) * amount))
  return printf('#%02x%02x%02x', c[0], c[1], c[2])
enddef

# Define `name` with the foreground of `from` (if any), attributes `attr`
# and an optional [guibg, ctermbg].
def Hi(name: string, from: string, attr: string, bg: list<string> = ['', '']): void
  var cmd: string = 'hi ' .. name .. ' term=' .. attr .. ' cterm=' .. attr .. ' gui=' .. attr
  if from != ''
    var fgs: list<string> = Color(from, 'fg')
    var gfg: string = fgs[0]
    var cfg: string = fgs[1]
    if gfg =~ '^#'
      cmd ..= ' guifg=' .. gfg
    endif
    if cfg =~ '^\d\+$'
      cmd ..= ' ctermfg=' .. cfg
    endif
  endif
  if bg[0] != ''
    cmd ..= ' guibg=' .. bg[0]
  endif
  if bg[1] != ''
    cmd ..= ' ctermbg=' .. bg[1]
  endif
  execute 'hi clear ' .. name
  execute cmd
enddef

export def Highlights(): void
  var dark: bool = &background == 'dark'
  var cterm256: bool = str2nr(&t_Co) >= 256
  var bg: string = Color('Normal', 'bg')[0]
  var fg: string = Color('Normal', 'fg')[0]
  bg = bg =~ '^#\x\{6}$' ? bg : (dark ? '#1e1e1e' : '#ffffff')
  fg = fg =~ '^#\x\{6}$' ? fg : (dark ? '#d0d0d0' : '#202020')
  var block_bg: list<string> = [Blend(bg, fg, 0.07), cterm256 ? (dark ? '235' : '255') : '']
  var code_bg: list<string> = [Blend(bg, fg, 0.16), cterm256 ? (dark ? '238' : '253') : '']

  Hi('PrettyViewH1', 'Title', 'bold')
  Hi('PrettyViewH2', 'Title', 'bold')
  Hi('PrettyViewH3', 'Function', 'bold')
  Hi('PrettyViewH4', 'Identifier', 'bold')
  Hi('PrettyViewH5', 'Statement', 'bold')
  Hi('PrettyViewH6', 'Comment', 'bold')
  Hi('PrettyViewRule', 'LineNr', 'NONE')
  Hi('PrettyViewBold', '', 'bold')
  Hi('PrettyViewItalic', '', 'italic')
  Hi('PrettyViewBoldItalic', '', 'bold,italic')
  Hi('PrettyViewStrike', 'Comment', 'strikethrough')
  Hi('PrettyViewCode', 'String', 'NONE', code_bg)
  Hi('PrettyViewCodeBlock', '', 'NONE', block_bg)
  Hi('PrettyViewCodeLang', 'Comment', 'italic', block_bg)
  Hi('PrettyViewLink', hlexists('Underlined') ? 'Underlined' : 'Identifier', 'underline')
  Hi('PrettyViewImage', 'Special', 'italic')
  Hi('PrettyViewFootnote', 'Comment', 'NONE')
  Hi('PrettyViewQuote', 'Comment', 'italic')
  Hi('PrettyViewQuoteBar', 'LineNr', 'NONE')
  Hi('PrettyViewNote', 'Identifier', 'bold')
  Hi('PrettyViewTip', 'String', 'bold')
  Hi('PrettyViewImportant', 'Statement', 'bold')
  Hi('PrettyViewWarning', 'WarningMsg', 'bold')
  Hi('PrettyViewCaution', 'ErrorMsg', 'bold')
  Hi('PrettyViewBullet', 'Special', 'NONE')
  Hi('PrettyViewTaskDone', 'String', 'NONE')
  Hi('PrettyViewTaskTodo', 'Comment', 'NONE')
  Hi('PrettyViewTableHeader', '', 'bold')
  Hi('PrettyViewBorder', 'LineNr', 'NONE')
  if exists('#User#PrettyViewHighlights')
    doautocmd <nomodeline> User PrettyViewHighlights
  endif
enddef

# Prop types need their highlight groups, so define those first.
def EnsureTypes(): void
  if types_ready
    return
  endif
  Highlights()
  for [name, v] in items(TYPES)
    if empty(prop_type_get('prettyview_' .. name))
      prop_type_add('prettyview_' .. name, {highlight: v[0], priority: v[1], combine: true})
    endif
  endfor
  types_ready = true
enddef

# ---------------------------------------------------------------------------
# Rendering into the current buffer (which must be a preview buffer)

# [text width, left margin] for the current window
def Width(): list<number>
  var margin: number = get(g:, 'prettyview_margin', 2)
  var avail: number = winwidth(0) - 2 * margin - 1
  return [min([max([avail, 20]), get(g:, 'prettyview_max_width', 100)]), margin]
enddef

# GitHub-style heading anchor; `seen` counts duplicates.
def Slug(text: string, seen: dict<number>): string
  var str: string = tolower(text)
  str = substitute(str, '[^[:alnum:][:space:]_\-' .. nr2char(0xc0) .. '-' .. nr2char(0xffff) .. ']', '', 'g')
  str = substitute(trim(str), ' ', '-', 'g')
  var base: string = str
  var k: number = get(seen, base, 0)
  if k > 0
    str = base .. '-' .. k
  endif
  seen[base] = k + 1
  return str
enddef

export def Refill(): void
  var pv: dict<any> = b:prettyview
  if !bufexists(pv.src)
    return
  endif
  EnsureTypes()
  var size: list<number> = Width()
  var width: number = size[0]
  var margin: number = size[1]
  var images: bool = image.Enabled()
  var rendered: list<dict<any>> = render.Render(getbufline(pv.src, 1, '$'), width, {images: images})
  if images
    image.Clear(bufnr())
    rendered = image.Expand(rendered, fnamemodify(bufname(pv.src), ':p:h'), width)
  endif
  var pad: string = repeat(' ', margin)

  var view: dict<number> = winsaveview()
  setlocal modifiable noreadonly
  silent deletebufline(bufnr(), 1, '$')
  setline(1, mapnew(rendered, (_, l) => l.t == '' ? '' : pad .. l.t))

  pv.map = []
  pv.links = []
  pv.anchors = {}
  pv.headings = []
  var seen: dict<number> = {}
  var langs: list<list<any>> = []
  var lnum: number = 0
  for l in rendered
    lnum += 1
    add(pv.map, l.s)
    for p in l.p
      if p[1] <= 0
        continue
      endif
      prop_add(lnum, p[0] + margin + 1, {length: p[1], type: 'prettyview_' .. p[2]})
      if p[2] == 'link'
        add(pv.links, [lnum, p[0] + margin + 1, p[0] + margin + p[1], p[3]])
      endif
    endfor
    for [col, n, url] in get(l, 'links', [])
      add(pv.links, [lnum, col + margin + 1, col + margin + n, url])
    endfor
    if has_key(l, 'heading')
      pv.anchors[Slug(l.heading, seen)] = lnum
      add(pv.headings, lnum)
    endif
    var lang: string = get(l, 'lang', '')
    if lang != ''
      if !empty(langs) && langs[-1][0] == lang && langs[-1][2] == lnum - 1
        langs[-1][2] = lnum
      else
        add(langs, [lang, lnum, lnum])
      endif
    endif
  endfor
  setlocal nomodifiable nomodified

  if images
    image.Show(rendered, margin)
  endif
  Syntax(langs)
  ClearMatches()
  winrestview(view)
enddef

# Other plugins' window matches (e.g. trailing-whitespace highlighters,
# which light up the padding of code blocks) don't belong in a preview.
def ClearMatches(): void
  if get(g:, 'prettyview_clear_matches', true)
    clearmatches()
  endif
enddef

# Box borders get a syntax match; fenced code gets the language's syntax.
def Syntax(langs: list<list<any>>): void
  syntax clear
  syntax match PrettyViewBorder /[─│┌┐└┘├┤┬┴┼]/
  b:current_syntax = 'prettyview'
  if !get(g:, 'prettyview_code_syntax', true)
    return
  endif
  var included: dict<bool> = {}
  var k: number = 0
  for [lang, first, last] in langs
    var syn: string = get(LANG_ALIAS, lang, lang)
    if syn == '' || syn !~ '^[[:alnum:]_]\+$'
      continue
    endif
    if !has_key(included, syn)
      included[syn] = false
      if !empty(globpath(&runtimepath, 'syntax/' .. syn .. '.vim'))
        try
          unlet! b:current_syntax
          execute 'silent syntax include @PrettyViewLang_' .. syn .. ' syntax/' .. syn .. '.vim'
          included[syn] = true
        catch
        endtry
      endif
    endif
    if included[syn]
      k += 1
      execute printf('syntax region PrettyViewCode%d start=/\%%%dl/ end=/\%%%dl$/ keepend contains=@PrettyViewLang_%s',
        k, first, last, syn)
    endif
  endfor
  syntax sync fromstart
  b:current_syntax = 'prettyview'
enddef

# ---------------------------------------------------------------------------
# Line mapping between source and preview

def ToPreview(map: list<number>, srcline: number): number
  var best: number = 1
  var bestsrc: number = -1
  for i in range(len(map))
    if map[i] > bestsrc && map[i] <= srcline
      best = i + 1
      bestsrc = map[i]
    endif
  endfor
  return best
enddef

def ToSource(map: list<number>, line: number): number
  var i: number = line - 1
  while i >= 0 && get(map, i, 0) == 0
    i -= 1
  endwhile
  if i < 0
    i = line - 1
    while i < len(map) && map[i] == 0
      i += 1
    endwhile
  endif
  return max([1, get(map, i, 1)])
enddef

# Show `line` keeping it `row` screen lines below the top of the window.
def Place(line: number, row: number): void
  winrestview({lnum: line, col: 0, topline: max([1, line - row])})
enddef

# ---------------------------------------------------------------------------
# Preview buffer setup

def SetupPreview(src: number, mode: string): void
  setlocal buftype=nofile bufhidden=wipe noswapfile nobuflisted
  setlocal nonumber norelativenumber nolist nowrap nospell nocursorcolumn
  setlocal signcolumn=no foldcolumn=0 colorcolumn= conceallevel=0 nofoldenable
  setlocal filetype=prettyview
  var base: string = 'PrettyView: ' .. fnamemodify(bufname(src), ':t')
  var name: string = base
  var k: number = 1
  while bufexists(name)
    k += 1
    name = base .. ' (' .. k .. ')'
  endwhile
  # noautocmd: other plugins (e.g. gitgutter) track renames and get confused
  execute 'noautocmd silent! keepalt file ' .. fnameescape(name)
  b:prettyview = {src: src, mode: mode, map: []}

  nnoremap <buffer> <silent> q <ScriptCmd>Toggle()<CR>
  nnoremap <buffer> <silent> <CR> <ScriptCmd>Follow()<CR>
  nnoremap <buffer> <silent> gx <ScriptCmd>Follow()<CR>
  nnoremap <buffer> <silent> ]] <ScriptCmd>Heading(1)<CR>
  nnoremap <buffer> <silent> [[ <ScriptCmd>Heading(-1)<CR>
  nnoremap <buffer> <silent> R <ScriptCmd>Refill()<CR>

  # plugins re-add their matches when a window shows the buffer
  autocmd BufWinEnter <buffer> ClearMatches()

  # image popups are not tied to the buffer's lifetime: close them ourselves
  execute 'autocmd BufWipeout <buffer=' .. bufnr() .. '> ++once image.Clear(' .. bufnr() .. ')'
enddef

# Re-render preview windows whose width changed (VimResized / WinResized).
export def OnResize(): void
  for w in range(1, winnr('$'))
    var buf: number = winbufnr(w)
    if !empty(getbufvar(buf, 'prettyview', {})) && getbufvar(buf, 'prettyview_width', -1) != winwidth(w)
      setbufvar(buf, 'prettyview_width', winwidth(w))
      win_execute(win_getid(w), 'call prettyview#Refill()')
    endif
  endfor
enddef

# ---------------------------------------------------------------------------
# Commands

def HasTextprop(): bool
  if has('textprop')
    return true
  endif
  echohl ErrorMsg | echomsg 'PrettyView needs Vim 9 with +textprop' | echohl None
  return false
enddef

export def Toggle(): void
  if exists('b:prettyview')
    Close()
    return
  endif
  if !HasTextprop()
    return
  endif
  var src: number = bufnr()
  var srcline: number = line('.')
  var row: number = winline() - 1
  var wopts: dict<any> = {}
  for o in WOPTS
    wopts[o] = getwinvar(0, '&' .. o)
  endfor
  var matches: list<dict<any>> = getmatches()
  silent keepalt hide enew
  SetupPreview(src, 'inplace')
  b:prettyview.wopts = wopts
  b:prettyview.matches = matches
  b:prettyview_width = winwidth(0)
  Refill()
  Place(ToPreview(b:prettyview.map, srcline), row)
enddef

def Close(): void
  var pv: dict<any> = b:prettyview
  if pv.mode == 'split'
    close
    return
  endif
  var line: number = ToSource(pv.map, line('.'))
  var row: number = winline() - 1
  if !bufexists(pv.src)
    bwipeout
    return
  endif
  execute 'silent keepalt buffer ' .. pv.src
  for [o, v] in items(get(pv, 'wopts', {}))
    setwinvar(0, '&' .. o, v)
  endfor
  if has_key(pv, 'matches')
    setmatches(pv.matches)
  endif
  Place(line, row)
enddef

# Window numbers of split previews showing buffer src.
def SplitWindows(src: number): list<number>
  return filter(range(1, winnr('$')), (_, w) => {
    var pv: dict<any> = getbufvar(winbufnr(w), 'prettyview', {})
    return get(pv, 'src', -1) == src && get(pv, 'mode', '') == 'split'
  })
enddef

export def Split(): void
  if exists('b:prettyview')
    Close()
    return
  endif
  if !HasTextprop()
    return
  endif
  var src: number = bufnr()
  var wins: list<number> = SplitWindows(src)
  if !empty(wins)
    execute wins[0] .. 'close'
    return
  endif
  var srcwin: number = win_getid()
  execute get(g:, 'prettyview_split', 'vertical rightbelow new')
  SetupPreview(src, 'split')
  b:prettyview_width = winwidth(0)
  Refill()
  win_gotoid(srcwin)

  augroup prettyview_source
    execute 'autocmd! * <buffer=' .. src .. '>'
    execute 'autocmd TextChanged,InsertLeave,BufWritePost <buffer=' .. src .. '> Refresh(' .. src .. ')'
    execute 'autocmd TextChangedI <buffer=' .. src .. '> RefreshLater(' .. src .. ')'
    execute 'autocmd CursorMoved,CursorMovedI <buffer=' .. src .. '> Sync(' .. src .. ')'
  augroup END
  Sync(src)
enddef

def PreviewIds(src: number): list<number>
  return mapnew(SplitWindows(src), (_, w) => win_getid(w))
enddef

def Refresh(src: number): void
  var ids: list<number> = PreviewIds(src)
  if empty(ids)
    execute 'autocmd! prettyview_source * <buffer=' .. src .. '>'
    return
  endif
  for id in ids
    win_execute(id, 'call prettyview#Refill()')
  endfor
  Sync(src)
enddef

def RefreshLater(src: number): void
  if refresh_timer >= 0
    timer_stop(refresh_timer)
  endif
  refresh_timer = timer_start(300, (_) => {
    refresh_timer = -1
    Refresh(src)
  })
enddef

# Scroll split previews so they show what the source cursor is on.
def Sync(src: number): void
  if !get(g:, 'prettyview_scroll_sync', true) || bufnr() != src
    return
  endif
  var srcline: number = line('.')
  var row: number = winline() - 1
  for id in PreviewIds(src)
    var map: list<number> = getbufvar(winbufnr(id), 'prettyview').map
    var target: number = ToPreview(map, srcline)
    win_execute(id, printf('call winrestview({"lnum": %d, "col": 0, "topline": %d})',
      target, max([1, target - row])))
  endfor
enddef

# ---------------------------------------------------------------------------
# Links and navigation

export def Heading(dir: number): void
  var hs: list<number> = get(b:prettyview, 'headings', [])
  var cur: number = line('.')
  var cands: list<number> = dir > 0
    ? filter(copy(hs), (_, v) => v > cur)
    : reverse(filter(copy(hs), (_, v) => v < cur))
  if !empty(cands)
    execute 'normal! ' .. cands[0] .. 'Gzt'
  endif
enddef

export def Follow(): void
  var col: number = col('.')
  var url: string = ''
  for [lnum, s, e, u] in b:prettyview.links
    if lnum == line('.') && col >= s && col <= e
      url = u
    endif
  endfor
  if url == ''
    return
  endif
  if url =~ '^#'
    var target: number = get(b:prettyview.anchors, tolower(url[1 :]), 0)
    if target > 0
      execute "normal! m'"
      execute 'normal! ' .. target .. 'Gzt'
    else
      echohl WarningMsg | echo 'PrettyView: no heading ' .. url | echohl None
    endif
  elseif url =~ '^\a[[:alnum:]+.-]*:' && url !~ '^\a:[\\/]'
    OpenExternal(url)
  else
    var base: string = fnamemodify(bufname(b:prettyview.src), ':p:h')
    var path: string = substitute(url, '#.*$', '', '')
    path = path =~ '^[\\/]\|^\a:[\\/]' ? path : base .. '/' .. path
    if filereadable(path) || isdirectory(path)
      execute 'edit ' .. fnameescape(path)
    else
      echohl WarningMsg | echo 'PrettyView: cannot open ' .. url | echohl None
    endif
  endif
enddef

def OpenExternal(url: string): void
  if exists('*openbrowser#open')
    call('openbrowser#open', [url])
  elseif has('win32')
    job_start(['rundll32', 'url.dll,FileProtocolHandler', url])
  elseif has('mac')
    job_start(['open', url])
  else
    job_start(['xdg-open', url])
  endif
  echo 'Opening ' .. url
enddef
