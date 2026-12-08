vim9script
# autoload/prettyview/image.vim - show markdown images in popups (PoC)
#
# Needs Vim 9.2.0612+ built with +image (popup `image` option).  Vim takes
# raw RGBA pixels, not image files, so tools/decode_image.py (Python with
# Pillow) decodes and scales each image first.  Pillow cannot read SVG, so
# when resvg is installed the decoder rasterizes SVGs with it.
#
# Flow: the renderer puts each image of an image-only paragraph on its own
# caption line.  Expand() decodes the image and inserts blank lines under the
# caption to make room; Show() anchors a popup holding the pixels to a text
# property on the caption, so it scrolls with the text.

#
# Remote (http/https) images are only fetched when g:prettyview_remote_images
# trusts their host.  tools/fetch_image.py downloads them in a background job
# into Vim's temp dir (once per url per session); until then they show as
# captions, and every preview is re-rendered when a download finishes.

const DECODER: string = expand('<sfile>:p:h:h:h') .. '/tools/decode_image.py'
const FETCHER: string = expand('<sfile>:p:h:h:h') .. '/tools/fetch_image.py'
const ANCHOR: string = 'prettyview_imganchor'

# decoded images: key -> {data: blob, width: number, height: number}
var cache: dict<dict<any>> = {}
# preview buffer number -> popup ids
var popups: dict<list<number>> = {}
# remote url -> downloaded file ('' when the download failed)
var downloads: dict<string> = {}
# remote urls being downloaded
var pending: dict<bool> = {}
var redraw_timer: number = -1

def Python(): string
  return get(g:, 'prettyview_python', has('win32') ? 'python' : 'python3')
enddef

export def Enabled(): bool
  return get(g:, 'prettyview_images', true) && has('image') && executable(Python()) == 1
enddef

# [width, height] of a screen cell in pixels.
def CellPixels(): list<number>
  if exists('g:prettyview_cell_pixels')
    return g:prettyview_cell_pixels
  endif
  if exists('*getcellpixels')
    var px: list<number> = call('getcellpixels', [])
    if len(px) == 2 && px[0] > 0 && px[1] > 0
      return px
    endif
  endif
  return [8, 17]
enddef

# Whether g:prettyview_remote_images lets us download `url`: off by default;
# true trusts every host, a list trusts those hosts and their subdomains.
export def RemoteAllowed(url: string): bool
  var host: string = tolower(matchstr(url, '^\chttps\=://\%([^/?#@]*@\)\=\zs[^/?#:]\+'))
  if host == ''
    return false
  endif
  if !has('job')
    return false
  endif
  var trust: any = get(g:, 'prettyview_remote_images', false)
  if type(trust) == v:t_list
    for h in trust
      var t: string = tolower(type(h) == v:t_string ? h : string(h))
      if host == t || host =~ '\V.' .. escape(t, '\') .. '\$'
        return true
      endif
    endfor
    return false
  endif
  return !!trust
enddef

# Re-render every open preview (after downloads finish), once per batch.
def RedrawLater(): void
  if redraw_timer >= 0
    return
  endif
  redraw_timer = timer_start(50, (_) => {
    redraw_timer = -1
    for info in getwininfo()
      if !empty(getbufvar(info.bufnr, 'prettyview', {}))
        win_execute(info.winid, 'call prettyview#Refill()')
      endif
    endfor
  })
enddef

def Fetch(url: string): void
  pending[url] = true
  var out: string = tempname()
  var err: list<string> = []
  var cmd: list<string> = [Python(), '-I', FETCHER, url, tr(out, '\', '/')]
  var fetch_job: job = job_start(cmd, {
    in_io: 'null', out_io: 'null',
    err_cb: (_, msg) => add(err, msg),
    exit_cb: (_, status) => {
      remove(pending, url)
      downloads[url] = status == 0 && filereadable(out) ? out : ''
      if status != 0
        echomsg join(err, ' ')
      endif
      RedrawLater()
    },
  })
  if job_status(fetch_job) == 'fail'
    remove(pending, url)
    downloads[url] = ''
  endif
enddef

# Downloaded file for a trusted remote url; starts the download and returns ''
# while there is none yet.
def Remote(url: string): string
  if !RemoteAllowed(url)
    return ''
  endif
  if has_key(downloads, url)
    return downloads[url]
  endif
  if !has_key(pending, url)
    Fetch(url)
  endif
  return ''
enddef

# File to decode for an image url, or '' when there is none (yet).
def Resolve(url: string, dir: string): string
  if url =~? '^https\=://'
    return Remote(url)
  endif
  if url == '' || url =~ '^\a[[:alnum:]+.-]*:' && url !~ '^\a:[\\/]' && url !~ '^file:'
    return ''
  endif
  var path: string = substitute(url, '^file://', '', '')
  path = substitute(path, '[?#].*$', '', '')
  path = substitute(path, '%\(\x\x\)', '\=nr2char(str2nr(submatch(1), 16))', 'g')
  if path !~ '^[\\/]\|^\a:[\\/]'
    path = dir .. '/' .. path
  endif
  return filereadable(path) ? path : ''
enddef

# Decode `path` to fit in max_w x max_h pixels; {} when that fails.
def Decode(path: string, max_w: number, max_h: number): dict<any>
  # SVGs are rasterized with resvg when it is installed
  var resvg: string = get(g:, 'prettyview_resvg', 'resvg')
  resvg = executable(resvg) == 1 ? exepath(resvg) : ''
  var key: string = path .. '|' .. max_w .. 'x' .. max_h .. '|' .. getftime(path) .. '|' .. resvg
  if has_key(cache, key)
    return cache[key]
  endif
  var out: string = tempname()
  # forward slashes: backslashes in Windows paths get eaten when 'shell' is a
  # POSIX shell (e.g. Vim started from Git Bash); Python accepts either
  var args: list<string> = [Python(), '-I', DECODER, path, string(max_w), string(max_h), out]
  if resvg != ''
    add(args, resvg)
  endif
  var cmd: string = join(mapnew(args, (_, a) => shellescape(tr(a, '\', '/'))))
  var res: list<string> = mapnew(systemlist(cmd), (_, v) => trim(v))
  var img: dict<any> = {}
  if v:shell_error == 0 && !empty(res) && res[-1] =~ '^\d\+ \d\+$'
    var wh: list<string> = split(res[-1])
    img = {data: readblob(out), width: str2nr(wh[0]), height: str2nr(wh[1])}
  else
    echomsg 'prettyview: ' .. join(res, ' ')
  endif
  delete(out)
  cache[key] = img
  return img
enddef

# Decode the images on caption lines (those with `img`) and insert blank
# lines under each to reserve its height.  Caption lines get `imgdata`.
export def Expand(rendered: list<dict<any>>, dir: string, width: number): list<dict<any>>
  var cell: list<number> = CellPixels()
  var max_w: number = width * cell[0]
  var max_h: number = get(g:, 'prettyview_image_max_rows', 20) * cell[1]
  var out: list<dict<any>> = []
  for l in rendered
    add(out, l)
    var path: string = Resolve(get(l, 'img', ''), dir)
    if path == ''
      continue
    endif
    var img: dict<any> = Decode(path, max_w, max_h)
    if empty(img)
      continue
    endif
    l.imgdata = img
    var rows: number = (img.height + cell[1] - 1) / cell[1]
    for _ in range(rows)
      add(out, {t: '', p: [], s: l.s})
    endfor
  endfor
  return out
enddef

# Create the popups for the current (preview) buffer, which must already
# hold `rendered`.  Each popup sits just under its caption line.
export def Show(rendered: list<dict<any>>, margin: number): void
  if empty(prop_type_get(ANCHOR))
    prop_type_add(ANCHOR, {})
  endif
  var buf: number = bufnr()
  var ids: list<number> = []
  var k: number = 0
  for i in range(len(rendered))
    var l: dict<any> = rendered[i]
    if !has_key(l, 'imgdata')
      continue
    endif
    k += 1
    # Zero width: a textprop popup goes after the end of its property, so this
    # puts the image's top-left corner right under the caption's first cell.
    prop_add(i + 1, margin + 1, {type: ANCHOR, length: 0, id: k})
    add(ids, popup_create('', {
      textprop: ANCHOR,
      textpropid: k,
      textpropwin: win_getid(),
      pos: 'topleft',
      line: 0,
      col: 0,
      image: {data: l.imgdata.data, width: l.imgdata.width, height: l.imgdata.height},
      fixed: true,
      wrap: false,
      zindex: 50,
      highlight: 'Normal',
    }))
  endfor
  popups[string(buf)] = ids
enddef

export def Clear(buf: number): void
  var key: string = string(buf)
  for id in get(popups, key, [])
    popup_close(id)
  endfor
  if has_key(popups, key)
    remove(popups, key)
  endif
enddef
