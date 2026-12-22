vim9script
# autoload/prettyview/render.vim - turn markdown lines into styled lines
#
# The renderer is pure: it takes a list of source lines and a width and
# returns a list of rendered lines.  Each rendered line is a dict:
#   t        the text
#   p        list of [col0, length, type] or [col0, length, 'link', url]
#            (byte offsets, 0-based)
#   s        source line number this line came from (0 for blank fillers)
#   lang     (code lines only) the fenced language
#   heading  (first line of a heading only) the plain heading text
#   level    (first line of a heading only) the heading level
#
# Offsets are bytes throughout, because text properties use byte columns.
# Vim9 indexes strings by character, so byte access goes through strpart().

const NBSP: string = nr2char(0xa0)
const LIST_RE: string = '^\( *\)\([-*+]\|\d\{1,9}[.)]\)\( \+\|$\)\(.*\)$'
const HTML_HEADING_RE: string = '\c^\s\{0,3}<h\([1-6]\)\%(\s[^>]*\)\=>\(.*\)</h\1\s*>\s*$'
const TABLE_SEP: string = '^\s*|\=\s*:\=-\+:\=\s*\%(|\s*:\=-\+:\=\s*\)*|\=\s*$'
const REF_RE: string = '^\s\{0,3}\[\([^\]^][^\]]*\)\]:\s*<\=\([^[:space:]>]\+\)>\=\%(\s\+.*\)\=$'
const INLINE_SPECIAL: string = '[\\`*_~[!<&h]'
const ENTITIES: dict<string> = {
  amp: '&', lt: '<', gt: '>', quot: '"', apos: "'",
  nbsp: nr2char(0xa0), copy: '©', reg: '®', trade: '™',
  mdash: '—', ndash: '–', hellip: '…', rarr: '→',
  larr: '←', uarr: '↑', darr: '↓', times: '×', middot: '·',
  laquo: '«', raquo: '»', deg: '°', check: '✓'}
const ALERTS: list<string> = ['note', 'tip', 'important', 'warning', 'caution']
const HTML_STYLE: dict<string> = {
  b: 'bold', strong: 'bold', em: 'italic', i: 'italic',
  code: 'code', kbd: 'code', del: 'strike', 's': 'strike'}

# ---------------------------------------------------------------------------
# Public entry points

export def Glyphs(): dict<any>
  var nerd: bool = &guifont =~? 'nerd'
  var glyphs: dict<any> = {
    bullets: ['•', '◦', '▪'],
    task_todo: nerd ? nr2char(0xf096) : '[ ]',
    task_done: nerd ? nr2char(0xf14a) : '[x]',
    quote: '▌',
    hr: '─',
    h1: '━',
    h2: '─',
  }
  return extend(glyphs, get(g:, 'prettyview_glyphs', {}))
enddef

# opts.images: put each image of an image-only paragraph on its own line,
# tagged with `img: url`, so the caller can show the picture under it.
export def Render(lines: list<string>, width: number, opts: dict<any> = {}): list<dict<any>>
  var ctx: dict<any> = {depth: 0, tight: false, refs: {}, glyphs: Glyphs(),
    images: get(opts, 'images', false)}
  var L: list<string> = mapnew(lines, (_, v) => Clean(v))
  # YAML front matter: show it as a yaml code block
  if !empty(L) && L[0] =~ '^---\s*$'
    var e: number = indexof(L[1 :], (_, v) => v =~ '^\(---\|\.\.\.\)\s*$')
    if e >= 0
      L[0] = '```yaml'
      L[e + 1] = '```'
    endif
  endif
  CollectRefs(L, ctx)
  return Blocks(L, range(1, len(L)), max([width, 10]), ctx)
enddef

# ---------------------------------------------------------------------------
# Helpers

def Clean(line: string): string
  var str: string = substitute(line, '\r$', '', '')
  var i: number = stridx(str, "\t")
  while i >= 0
    var col: number = strdisplaywidth(strpart(str, 0, i))
    str = strpart(str, 0, i) .. repeat(' ', 4 - col % 4) .. strpart(str, i + 1)
    i = stridx(str, "\t")
  endwhile
  return str
enddef

def Mk(text: string, props: list<list<any>>, src: number): dict<any>
  return {t: text, p: props, s: src}
enddef

def RefKey(label: string): string
  return tolower(substitute(trim(label), '\s\+', ' ', 'g'))
enddef

def Sum(nums: list<number>): number
  var total: number = 0
  for x in nums
    total += x
  endfor
  return total
enddef

# The single byte at byte offset i ('' past the end).
def ByteAt(str: string, i: number): string
  return i < 0 ? '' : strpart(str, i, 1)
enddef

def CollectRefs(L: list<string>, ctx: dict<any>): void
  var infence: bool = false
  for l in L
    if l =~ '^\s\{0,3}\(```\|\~\~\~\)'
      infence = !infence
    elseif !infence
      var m: list<string> = matchlist(l, REF_RE)
      if !empty(m)
        ctx.refs[RefKey(m[1])] = m[2]
      endif
    endif
  endfor
enddef

# Does this line start a block that ends a paragraph?
def Interrupts(line: string): bool
  return line =~ '^\s\{0,3}\%(`\{3,}\|\~\{3,}\|#\{1,6}\%(\s\|$\)\|>\|[-*+]\s\+\S\|1[.)]\s\+\S\|<!--\)'
    || line =~ '^\s\{0,3}\([-*_]\)\%(\s*\1\)\{2,}\s*$'
    || line =~ HTML_HEADING_RE
enddef

# Prefix every line (first line gets `first`, others `rest`), shifting props.
def Prefix(lines: list<dict<any>>, first: string, rest: string, ptype: string): list<dict<any>>
  var out: list<dict<any>> = []
  var k: number = 0
  for l in lines
    var pre: string = k == 0 ? first : rest
    if l.t == ''
      pre = substitute(pre, '\s\+$', '', '')
    endif
    var nl: dict<any> = copy(l)
    nl.t = pre .. l.t
    nl.p = []
    if ptype != '' && pre =~ '\S'
      var ps: number = match(pre, '\S')
      var pe: number = matchend(pre, '.*\S')
      add(nl.p, [ps, pe - ps, ptype])
    endif
    for p in l.p
      add(nl.p, [p[0] + len(pre)] + p[1 :])
    endfor
    add(out, nl)
    k += 1
  endfor
  return out
enddef

# ---------------------------------------------------------------------------
# Block level

def Blocks(L: list<string>, N: list<number>, width: number, ctx: dict<any>): list<dict<any>>
  var blocks: list<list<dict<any>>> = []
  var n: number = len(L)
  var i: number = 0
  while i < n
    var line: string = L[i]

    if line =~ '^\s*$'
      i += 1
      continue
    endif

    # fenced code
    var m: list<string> = matchlist(line, '^\( \{0,3}\)\(`\{3,}\|\~\{3,}\)\s*\(.*\)$')
    if !empty(m) && (m[2][0] == '~' || m[3] !~ '`')
      var close: string = '^\s\{0,3}' .. (m[2][0] == '`' ? '`' : '\~') .. '\{' .. len(m[2]) .. ',}\s*$'
      var lang: string = matchstr(m[3], '^{\=\.\=\zs[^[:space:]{},]\+')
      var code: list<string> = []
      var nums: list<number> = []
      var j: number = i + 1
      while j < n && L[j] !~ close
        add(code, substitute(L[j], '^ \{0,' .. len(m[1]) .. '}', '', ''))
        add(nums, N[j])
        j += 1
      endwhile
      add(blocks, CodeBlock(code, nums, lang, width, N[i]))
      i = j + 1
      continue
    endif

    # HTML comment
    if line =~ '^\s*<!--'
      var j: number = i
      while j < n && L[j] !~ '-->'
        j += 1
      endwhile
      i = j + 1
      continue
    endif

    # ATX heading
    m = matchlist(line, '^\s\{0,3}\(#\{1,6}\)\%(\s\+\(.\{-}\)\)\=\%(\s\+#\+\)\=\s*$')
    if !empty(m)
      add(blocks, Heading(Inline(trim(m[2]), ctx), len(m[1]), width, N[i], ctx))
      i += 1
      continue
    endif

    # A standalone HTML heading ends the preceding paragraph, e.g. a logo.
    m = matchlist(line, HTML_HEADING_RE)
    if !empty(m)
      # Some READMEs use the heading itself as a wrapper for the logo.
      var title: dict<any> = Inline(trim(m[2]), ctx)
      var pics: list<dict<any>> = ctx.images ? ImageLines(title, N[i]) : []
      add(blocks, empty(pics) ? Heading(title, str2nr(m[1]), width, N[i], ctx) : pics)
      i += 1
      continue
    endif

    # horizontal rule
    if line =~ '^\s\{0,3}\([-*_]\)\%(\s*\1\)\{2,}\s*$'
      var rule: string = repeat(ctx.glyphs.hr, width)
      add(blocks, [Mk(rule, [[0, len(rule), 'rule']], N[i])])
      i += 1
      continue
    endif

    # table
    if line =~ '|' && i + 1 < n && L[i + 1] =~ TABLE_SEP && L[i + 1] =~ '|'
      var rows: list<string> = [line]
      var nums: list<number> = [N[i]]
      var j: number = i + 2
      while j < n && L[j] =~ '|' && !Interrupts(L[j])
        add(rows, L[j])
        add(nums, N[j])
        j += 1
      endwhile
      add(blocks, Table(rows, L[i + 1], nums, width, ctx))
      i = j
      continue
    endif

    # blockquote (and GitHub alerts)
    if line =~ '^\s\{0,3}>'
      var sub: list<string> = []
      var nums: list<number> = []
      var j: number = i
      while j < n
        var ln: string = L[j]
        if ln =~ '^\s\{0,3}>'
          add(sub, substitute(ln, '^\s\{0,3}> \=', '', ''))
        elseif ln !~ '^\s*$' && !empty(sub) && sub[-1] !~ '^\s*$' && !Interrupts(ln)
          add(sub, ln)
        else
          break
        endif
        add(nums, N[j])
        j += 1
      endwhile
      add(blocks, Quote(sub, nums, width, ctx))
      i = j
      continue
    endif

    # list
    if line =~ LIST_RE
      var res: list<any> = List(L, N, i, width, ctx)
      add(blocks, res[0])
      i = res[1]
      continue
    endif

    # indented code
    if line =~ '^ \{4}'
      var code: list<string> = []
      var nums: list<number> = []
      var j: number = i
      while j < n && (L[j] =~ '^ \{4}' || L[j] =~ '^\s*$')
        add(code, strpart(L[j], 4))
        add(nums, N[j])
        j += 1
      endwhile
      while !empty(code) && code[-1] =~ '^\s*$'
        remove(code, -1)
        remove(nums, -1)
      endwhile
      add(blocks, CodeBlock(code, nums, '', width, N[i]))
      i = j
      continue
    endif

    # link reference definition: hidden
    if line =~ REF_RE
      i += 1
      continue
    endif

    # paragraph (or setext heading)
    var para: list<string> = [line]
    var pnums: list<number> = [N[i]]
    var level: number = 0
    var j: number = i + 1
    while j < n
      var ln: string = L[j]
      if ln =~ '^\s*$'
        break
      elseif ln =~ '^\s\{0,3}=\+\s*$'
        level = 1
      elseif ln =~ '^\s\{0,3}-\+\s*$'
        level = 2
      elseif Interrupts(ln) || (ln =~ '|' && j + 1 < n && L[j + 1] =~ TABLE_SEP)
        break
      endif
      if level > 0
        j += 1
        break
      endif
      add(para, ln)
      add(pnums, N[j])
      j += 1
    endwhile
    if level > 0
      var text: string = join(mapnew(para, (_, v) => trim(v)))
      add(blocks, Heading(Inline(text, ctx), level, width, N[i], ctx))
    else
      add(blocks, Paragraph(para, pnums, width, ctx))
    endif
    i = j
  endwhile

  var out: list<dict<any>> = []
  for b in blocks
    if empty(b)
      continue
    endif
    if !empty(out) && !ctx.tight
      add(out, Mk('', [], 0))
    endif
    extend(out, b)
  endfor
  return out
enddef

def Paragraph(lines: list<string>, nums: list<number>, width: number, ctx: dict<any>): list<dict<any>>
  var text: string = ''
  var last: number = len(lines) - 1
  for k in range(len(lines))
    var ln: string = substitute(lines[k], '^\s\+', '', '')
    if k < last && ln =~ '\\$'
      ln = ln[: -2] .. "\n"
    elseif k < last && ln =~ '  $'
      ln = substitute(ln, '\s\+$', '', '') .. "\n"
    else
      ln = substitute(ln, '\s\+$', '', '') .. (k < last ? ' ' : '')
    endif
    text ..= ln
  endfor
  var r: dict<any> = Inline(text, ctx)
  if r.t =~ '^\_s*$'
    return []
  endif
  if ctx.images
    var pics: list<dict<any>> = ImageLines(r, nums[0])
    if !empty(pics)
      return pics
    endif
  endif
  var wrapped: list<dict<any>> = Wrap(r, width)
  var out: list<dict<any>> = []
  var cnt: number = len(wrapped)
  for k in range(cnt)
    var src: number = nums[min([len(nums) - 1, k * len(nums) / cnt])]
    add(out, Mk(wrapped[k].t, wrapped[k].p, src))
  endfor
  return out
enddef

# If the paragraph is nothing but images (a logo, a screenshot, a row of
# badges), return one caption line per image with `img` set to its source;
# otherwise [].  ImagePiece() puts the image's own src link right after its
# 'image' prop; a surrounding [..](href) link comes before it.
def ImageLines(r: dict<any>, src: number): list<dict<any>>
  var covered: list<bool> = repeat([false], len(r.t))
  var out: list<dict<any>> = []
  for i in range(len(r.p))
    var p: list<any> = r.p[i]
    if p[2] != 'image'
      continue
    endif
    var url: string = i + 1 < len(r.p) && r.p[i + 1][2] == 'link' ? r.p[i + 1][3] : ''
    for b in range(p[0], p[0] + p[1] - 1)
      covered[b] = true
    endfor
    var caption: string = strpart(r.t, p[0], p[1])
    var ln: dict<any> = Mk(caption, Clip(r.p, p[0], p[0] + p[1]), src)
    ln.img = url
    add(out, ln)
  endfor
  for b in range(len(r.t))
    if !covered[b] && strpart(r.t, b, 1) !~ '\_s'
      return []
    endif
  endfor
  return out
enddef

def Heading(r: dict<any>, level: number, width: number, lnum: number, ctx: dict<any>): list<dict<any>>
  var lines: list<dict<any>> = Wrap(r, width)
  if empty(lines)
    lines = [{t: '', p: []}]
  endif
  var out: list<dict<any>> = []
  for l in lines
    insert(l.p, [0, len(l.t), 'h' .. level])
    add(out, Mk(l.t, l.p, lnum))
  endfor
  out[0].heading = substitute(r.t, '\n', ' ', 'g')
  out[0].level = level
  if level <= 2
    var rule: string = repeat(level == 1 ? ctx.glyphs.h1 : ctx.glyphs.h2, width)
    add(out, Mk(rule, [[0, len(rule), 'rule']], lnum))
  endif
  return out
enddef

def CodeBlock(code: list<string>, nums: list<number>, lang: string, width: number, lnum: number): list<dict<any>>
  var maxw: number = 0
  for ln in code
    maxw = max([maxw, strdisplaywidth(ln)])
  endfor
  var boxw: number = max([width, maxw + 4])
  var out: list<dict<any>> = []
  if lang == ''
    var top: string = repeat(' ', boxw)
    add(out, Mk(top, [[0, len(top), 'codeblock']], lnum))
  else
    var top: string = repeat(' ', boxw - strdisplaywidth(lang) - 2) .. lang .. '  '
    add(out, Mk(top, [[0, len(top), 'codeblock'],
      [len(top) - len(lang) - 2, len(lang), 'codelang']], lnum))
  endif
  for k in range(len(code))
    var src_line: string = code[k]
    var text: string = '  ' .. src_line .. repeat(' ', boxw - 2 - strdisplaywidth(src_line))
    var ln: dict<any> = Mk(text, [[0, len(text), 'codeblock']], nums[k])
    ln.lang = tolower(lang)
    add(out, ln)
  endfor
  var bottom: string = repeat(' ', boxw)
  add(out, Mk(bottom, [[0, len(bottom), 'codeblock']], empty(nums) ? lnum : nums[-1]))
  return out
enddef

def Quote(lines: list<string>, lnums: list<number>, width: number, ctx: dict<any>): list<dict<any>>
  var sub: list<string> = copy(lines)
  var nums: list<number> = copy(lnums)
  var ptype: string = 'quotebar'
  var title: list<dict<any>> = []
  var am: list<string> = matchlist(get(sub, 0, ''), '^\s*\[!\(\a\+\)\]\s*$')
  if !empty(am) && index(ALERTS, tolower(am[1])) >= 0
    var kind: string = tolower(am[1])
    ptype = 'alert_' .. kind
    var name: string = toupper(kind[0]) .. kind[1 :]
    title = [Mk(name, [[0, len(name), ptype]], nums[0])]
    remove(sub, 0)
    remove(nums, 0)
  endif
  var inner: list<dict<any>> = title + Blocks(sub, nums, width - 2, extend(copy(ctx), {tight: false}))
  if empty(inner)
    return []
  endif
  var bar: string = ctx.glyphs.quote .. ' '
  var out: list<dict<any>> = Prefix(inner, bar, bar, ptype)
  if ptype == 'quotebar'
    for l in out
      insert(l.p, [len(bar), len(l.t) - len(bar), 'quote'])
    endfor
  endif
  return out
enddef

# Returns [rendered lines, index of the first line after the list].
def List(L: list<string>, N: list<number>, first: number, width: number, ctx: dict<any>): list<any>
  var n: number = len(L)
  var m0: list<string> = matchlist(L[first], LIST_RE)
  var ordered: bool = m0[2] =~ '\d'
  var start: number = ordered ? str2nr(m0[2]) : 0
  var entries: list<dict<any>> = []
  var loose: bool = false
  var j: number = first
  while j < n
    var m: list<string> = matchlist(L[j], LIST_RE)
    if empty(m) || (m[2] =~ '\d') != ordered
      break
    endif
    var ind: number = len(m[1])
    var pad: number = len(m[3])
    var ccol: number = ind + len(m[2]) + (pad > 4 || pad == 0 ? 1 : pad)
    var lines: list<string> = [pad > 4 ? repeat(' ', pad - 1) .. m[4] : m[4]]
    var nums: list<number> = [N[j]]
    var k: number = j + 1
    var blank: number = 0
    while k < n
      var ln: string = L[k]
      if ln =~ '^\s*$'
        blank += 1
        add(lines, '')
        add(nums, N[k])
        k += 1
        continue
      endif
      var lead: number = len(matchstr(ln, '^ *'))
      var is_item: bool = ln =~ LIST_RE
      if lead >= ccol || (is_item && lead > ind)
        if blank > 0
          loose = true
        endif
        blank = 0
        add(lines, strpart(ln, min([lead, ccol])))
        add(nums, N[k])
        k += 1
        continue
      endif
      if blank > 0 || is_item || Interrupts(ln)
        break
      endif
      # lazy continuation line
      add(lines, trim(ln))
      add(nums, N[k])
      k += 1
    endwhile
    while len(lines) > 1 && lines[-1] == ''
      remove(lines, -1)
      remove(nums, -1)
    endwhile
    add(entries, {lines: lines, nums: nums})
    j = k
    if blank > 0
      var nm: list<string> = j < n ? matchlist(L[j], LIST_RE) : []
      if !empty(nm) && (nm[2] =~ '\d') == ordered
        loose = true
      else
        break
      endif
    endif
  endwhile

  var out: list<dict<any>> = []
  var numw: number = len(string(start + len(entries) - 1))
  var sub: dict<any> = extend(copy(ctx), {depth: ctx.depth + 1, tight: !loose})
  var bullets: list<string> = ctx.glyphs.bullets
  for idx in range(len(entries))
    var it: dict<any> = entries[idx]
    var ptype: string = 'bullet'
    var glyph: string = ordered ? printf('%' .. numw .. 'd.', start + idx) : bullets[ctx.depth % len(bullets)]
    var tm: list<string> = matchlist(it.lines[0], '^\[\([ xX]\)\]\s\+\(.*\)$')
    if !empty(tm)
      var done: bool = tm[1] != ' '
      glyph = done ? ctx.glyphs.task_done : ctx.glyphs.task_todo
      ptype = done ? 'taskdone' : 'tasktodo'
      it.lines[0] = tm[2]
    endif
    var gw: number = strdisplaywidth(glyph) + 1
    var inner: list<dict<any>> = Blocks(it.lines, it.nums, width - gw, sub)
    if empty(inner)
      inner = [Mk('', [], it.nums[0])]
    endif
    if loose && idx > 0
      add(out, Mk('', [], 0))
    endif
    extend(out, Prefix(inner, glyph .. ' ', repeat(' ', gw), ptype))
  endfor
  return [out, j]
enddef

# ---------------------------------------------------------------------------
# Tables

def SplitRow(line: string): list<string>
  var str: string = trim(line)
  if str[0] == '|'
    str = str[1 :]
  endif
  if str =~ '|$' && str !~ '\\|$'
    str = str[: -2]
  endif
  var cells: list<string> = []
  var cur: string = ''
  var chars: list<string> = split(str, '\zs')
  var k: number = 0
  while k < len(chars)
    var ch: string = chars[k]
    if ch == '\' && get(chars, k + 1, '') == '|'
      cur ..= '|'
      k += 2
      continue
    endif
    if ch == '|'
      add(cells, trim(cur))
      cur = ''
    else
      cur ..= ch
    endif
    k += 1
  endwhile
  add(cells, trim(cur))
  return cells
enddef

def HBorder(left: string, mid: string, right: string, widths: list<number>): string
  return left .. join(mapnew(widths, (_, v) => repeat('─', v + 2)), mid) .. right
enddef

def Align(cell: string): string
  if cell =~ '^:.*:$'
    return 'c'
  elseif cell =~ ':$'
    return 'r'
  elseif cell =~ '^:'
    return 'l'
  endif
  return ''
enddef

def Table(rows: list<string>, sep: string, nums: list<number>, width: number, ctx: dict<any>): list<dict<any>>
  var aligns: list<string> = mapnew(SplitRow(sep), (_, c) => Align(c))
  var ncol: number = len(aligns)
  var cells: list<list<dict<any>>> = []
  for r in rows
    var cs: list<string> = SplitRow(r)
    cs = cs[: ncol - 1] + repeat([''], max([0, ncol - len(cs)]))
    add(cells, mapnew(cs, (_, c) => Inline(c, ctx)))
  endfor

  # natural and minimum column widths
  var nat: list<number> = repeat([1], ncol)
  var mn: list<number> = repeat([1], ncol)
  for row in cells
    for c in range(ncol)
      for seg in split(row[c].t, "\n")
        nat[c] = max([nat[c], strdisplaywidth(substitute(seg, '^ \+\| \+$', '', 'g'))])
        for word in split(seg, ' \+')
          mn[c] = max([mn[c], strdisplaywidth(word)])
        endfor
      endfor
    endfor
  endfor

  # too wide: give each column its minw, share the rest by natural width
  var avail: number = width - (3 * ncol + 1)
  var widths: list<number> = copy(nat)
  var minw: list<number> = mapnew(range(ncol), (_, c) => min([nat[c], max([min([mn[c], 24]), 6])]))
  if Sum(widths) > avail && Sum(minw) < avail
    var extra: number = avail - Sum(minw)
    var want: number = Sum(nat) - Sum(minw)
    widths = mapnew(range(ncol), (_, c) => minw[c] + (nat[c] - minw[c]) * extra / want)
  endif
  while Sum(widths) > avail
    var best: number = -1
    for c in range(ncol)
      if widths[c] > minw[c] && (best < 0 || widths[c] > widths[best])
        best = c
      endif
    endfor
    if best < 0
      break
    endif
    widths[best] -= 1
  endwhile

  # wrap every cell
  var wrapped: list<list<list<dict<any>>>> = []
  var heights: list<number> = []
  for row in cells
    var wr: list<list<dict<any>>> = []
    var h: number = 1
    for c in range(ncol)
      var wl: list<dict<any>> = Wrap(row[c], widths[c])
      if empty(wl)
        wl = [{t: '', p: []}]
      endif
      add(wr, wl)
      h = max([h, len(wl)])
    endfor
    add(wrapped, wr)
    add(heights, h)
  endfor
  var row_rules: bool = max(heights[1 :] + [1]) > 1

  var out: list<dict<any>> = [Mk(HBorder('┌', '┬', '┐', widths), [], nums[0])]
  var last: number = len(cells) - 1
  for ri in range(len(cells))
    var h: number = heights[ri]
    for k in range(h)
      var text: string = '│'
      var p: list<list<any>> = []
      for c in range(ncol)
        var wl: list<dict<any>> = wrapped[ri][c]
        var off: number = (h - len(wl)) / 2
        var cl: dict<any> = (k >= off && k - off < len(wl)) ? wl[k - off] : {t: '', p: []}
        var gap: number = widths[c] - strdisplaywidth(cl.t)
        var al: string = ri == 0 && aligns[c] == '' ? 'c' : aligns[c]
        var lp: number = al == 'r' ? gap : al == 'c' ? gap / 2 : 0
        text ..= ' ' .. repeat(' ', max([0, lp]))
        var start: number = len(text)
        text ..= cl.t
        if ri == 0 && cl.t != ''
          add(p, [start, len(cl.t), 'th'])
        endif
        for q in cl.p
          add(p, [q[0] + start] + q[1 :])
        endfor
        text ..= repeat(' ', max([0, gap - lp])) .. ' │'
      endfor
      add(out, Mk(text, p, nums[ri]))
    endfor
    if ri == 0 && last > 0
      add(out, Mk(HBorder('├', '┼', '┤', widths), [], nums[0]))
    elseif ri > 0 && ri < last && row_rules
      add(out, Mk(HBorder('├', '┼', '┤', widths), [], nums[ri]))
    endif
  endfor
  add(out, Mk(HBorder('└', '┴', '┘', widths), [], nums[-1]))
  return out
enddef

# ---------------------------------------------------------------------------
# Word wrapping of an inline result {t, p}

# Largest byte offset <= e such that t[s : offset] fits in width (>= 1 char).
def Fit(text: string, from: number, to: number, width: number): number
  var used: number = 0
  var p: number = from
  while p < to
    var ch: string = matchstr(text, '.', p)
    var cw: number = strdisplaywidth(ch)
    if used + cw > width && p > from
      break
    endif
    used += cw
    p += len(ch)
  endwhile
  return p
enddef

def Clip(props: list<list<any>>, from: number, to: number): list<list<any>>
  var out: list<list<any>> = []
  for p in props
    var ps: number = max([p[0], from])
    var pe: number = min([p[0] + p[1], to])
    if pe > ps
      add(out, [ps - from, pe - ps] + p[2 :])
    endif
  endfor
  return out
enddef

def Wrap(r: dict<any>, maxwidth: number): list<dict<any>>
  var text: string = r.t
  var width: number = max([maxwidth, 1])
  var ranges: list<list<number>> = []
  var segstart: number = 0
  for seg in split(text, "\n", true)
    var segend: number = segstart + len(seg)
    var ls: number = -1
    var le: number = -1
    var pos: number = segstart
    while true
      # not \S: in a string \S also matches the newline of a hard break
      var m: list<any> = matchstrpos(text, "[^ \t\n]\\+", pos)
      if m[1] < 0 || m[1] >= segend
        break
      endif
      var ws: number = m[1]
      var we: number = m[2]
      pos = we
      if ls < 0
        [ls, le] = [ws, ws]
      endif
      if strdisplaywidth(strpart(text, ls, we - ls)) <= width
        le = we
        continue
      endif
      if le > ls
        add(ranges, [ls, le])
        [ls, le] = [ws, ws]
        if strdisplaywidth(strpart(text, ws, we - ws)) <= width
          le = we
          continue
        endif
      endif
      # a single word wider than the line: hard split it
      var cs: number = ws
      while true
        var ce: number = Fit(text, cs, we, width)
        if ce >= we
          [ls, le] = [cs, we]
          break
        endif
        add(ranges, [cs, ce])
        cs = ce
      endwhile
    endwhile
    if ls >= 0 && le > ls
      add(ranges, [ls, le])
    endif
    segstart = segend + 1
  endfor
  return mapnew(ranges, (_, rg) => ({t: strpart(text, rg[0], rg[1] - rg[0]), p: Clip(r.p, rg[0], rg[1])}))
enddef

# ---------------------------------------------------------------------------
# Inline level: returns {t, p}

def Append(out: dict<any>, piece: dict<any>): void
  if piece.t == ''
    return
  endif
  var off: number = len(out.t)
  out.t ..= piece.t
  for p in piece.p
    add(out.p, [p[0] + off] + p[1 :])
  endfor
enddef

def Plain(text: string): dict<any>
  return {t: text, p: []}
enddef

def Inline(str: string, ctx: dict<any>): dict<any>
  var out: dict<any> = {t: '', p: []}
  var n: number = len(str)
  var i: number = 0
  var plain: string = ''
  while i < n
    # jump to the next byte that can start a token
    var j: number = match(str, INLINE_SPECIAL, i)
    if j < 0
      plain ..= strpart(str, i)
      break
    endif
    plain ..= strpart(str, i, j - i)
    i = j
    var r: list<any> = Token(strpart(str, i), ByteAt(str, i), ByteAt(str, i - 1), ctx)
    if r[0] == 0
      plain ..= ByteAt(str, i)
      i += 1
      continue
    endif
    Append(out, Plain(plain))
    plain = ''
    Append(out, r[1])
    i += r[0]
  endwhile
  Append(out, Plain(plain))
  return out
enddef

def Lit(text: string): list<any>
  return [len(text), Plain(text)]
enddef

def Styled(inner: dict<any>, style: string): dict<any>
  insert(inner.p, [0, len(inner.t), style])
  return inner
enddef

def ImagePiece(alt: string, url: string): dict<any>
  var text: string = '[' .. (alt =~ '\S' ? 'image: ' .. alt : 'image') .. ']'
  return {t: text, p: [[0, len(text), 'image'], [0, len(text), 'link', url]]}
enddef

# Try to parse an inline token at the start of `rest`; c is its first byte
# and prev the byte before it.  Returns [bytes consumed, piece]; consumed 0
# means "not a token".
def Token(rest: string, c: string, prev: string, ctx: dict<any>): list<any>
  if c == '\'
    if rest =~ '^\\[[:punct:]]'
      return [2, Plain(ByteAt(rest, 1))]
    endif
    return [0, {}]
  elseif c == '`'
    return CodeSpan(rest)
  elseif c == '*' || c == '_' || c == '~'
    return Emphasis(rest, c, prev, ctx)
  elseif c == '!'
    if ByteAt(rest, 1) != '['
      return [0, {}]
    endif
    var lk: dict<any> = ParseLink(strpart(rest, 1), ctx)
    if empty(lk)
      return [0, {}]
    endif
    return [1 + lk.len, ImagePiece(Inline(lk.label, ctx).t, lk.url)]
  elseif c == '['
    var fm: string = matchstr(rest, '^\[\^\zs[^\]]\+\ze\]')
    if fm != ''
      var text: string = '[' .. fm .. ']'
      return [len(fm) + 3, {t: text, p: [[0, len(text), 'footnote']]}]
    endif
    var lk: dict<any> = ParseLink(rest, ctx)
    if empty(lk)
      return [0, {}]
    endif
    var inner: dict<any> = Inline(lk.label, ctx)
    insert(inner.p, [0, len(inner.t), 'link', lk.url])
    return [lk.len, inner]
  elseif c == '<'
    return Angle(rest, ctx)
  elseif c == '&'
    return Entity(rest)
  elseif c == 'h'
    return BareUrl(rest, prev)
  endif
  return [0, {}]
enddef

def CodeSpan(rest: string): list<any>
  var run: string = matchstr(rest, '^`\+')
  var k: number = len(run)
  var j: number = k
  while true
    var m: list<any> = matchstrpos(rest, '`\+', j)
    if m[1] < 0
      return Lit(run)
    endif
    if len(m[0]) == k
      var code: string = substitute(strpart(rest, k, m[1] - k), '\n', ' ', 'g')
      if code =~ '^ .* $' && code =~ '\S'
        code = code[1 : -2]
      endif
      var text: string = NBSP .. code .. NBSP
      return [m[2], {t: text, p: [[0, len(text), 'code']]}]
    endif
    j = m[2]
  endwhile
  return Lit(run)
enddef

def Emphasis(rest: string, c: string, prev: string, ctx: dict<any>): list<any>
  var run: string = matchstr(rest, '^' .. (c == '*' ? '\*' : c == '~' ? '\~' : '_') .. '\+')
  var k: number = len(run)
  if k > 3 || (c == '~' && k != 2)
    return Lit(run)
  endif
  if k >= len(rest) || ByteAt(rest, k) =~ '\s' || (c == '_' && prev =~ '[[:alnum:]]')
    return Lit(run)
  endif
  var j: number = k
  while true
    var p: number = stridx(rest, run, j)
    if p < 0
      return Lit(run)
    endif
    var before: string = ByteAt(rest, p - 1)
    var after: string = ByteAt(rest, p + k)
    if before !~ '\s' && before != c && after != c && (c != '_' || after !~ '[[:alnum:]]')
      var style: string = c == '~' ? 'strike' : k == 1 ? 'italic' : k == 2 ? 'bold' : 'bolditalic'
      return [p + k, Styled(Inline(strpart(rest, k, p - k), ctx), style)]
    endif
    j = p + 1
  endwhile
  return Lit(run)
enddef

def Attr(tag: string, name: string): string
  return matchstr(tag, '\c\<' .. name .. '\s*=\s*["'']\zs[^"'']*')
enddef

# Autolinks, inline HTML tags and comments.
def Angle(rest: string, ctx: dict<any>): list<any>
  if rest =~ '^<!--'
    var p: number = stridx(rest, '-->')
    return p < 0 ? [0, {}] : [p + 3, Plain('')]
  endif
  var m: string = matchstr(rest, '^<\zs\a[[:alnum:]+.-]\{1,31}:[^<> ]*\ze>')
  if m != ''
    return [len(m) + 2, {t: m, p: [[0, len(m), 'link', m]]}]
  endif
  m = matchstr(rest, '^<\zs[[:alnum:]._%+-]\+@[[:alnum:].-]\+\ze>')
  if m != ''
    return [len(m) + 2, {t: m, p: [[0, len(m), 'link', 'mailto:' .. m]]}]
  endif
  var tag: string = matchstr(rest, '^</\=\a[[:alnum:]-]*\%(\s[^>]*\)\=/\=>')
  if tag == ''
    return [0, {}]
  endif
  var name: string = tolower(matchstr(tag, '^</\=\zs\a[[:alnum:]-]*'))
  var closing: bool = tag =~ '^</'
  if name == 'br'
    return [len(tag), Plain("\n")]
  endif
  if closing
    return [len(tag), Plain('')]
  endif
  if name == 'img'
    return [len(tag), ImagePiece(Attr(tag, 'alt'), Attr(tag, 'src'))]
  endif
  if name == 'a' || has_key(HTML_STYLE, name)
    var cl: list<any> = matchstrpos(rest, '\c</' .. name .. '\s*>', len(tag))
    if cl[1] >= 0
      var inner: dict<any> = Inline(strpart(rest, len(tag), cl[1] - len(tag)), ctx)
      if name == 'a'
        var href: string = Attr(tag, 'href')
        if href != '' && inner.t != ''
          insert(inner.p, [0, len(inner.t), 'link', href])
        endif
        return [cl[2], inner]
      endif
      var style: string = HTML_STYLE[name]
      if style == 'code'
        inner.t = NBSP .. inner.t .. NBSP
        inner.p = mapnew(inner.p, (_, q) => [q[0] + len(NBSP)] + q[1 :])
      endif
      return [cl[2], Styled(inner, style)]
    endif
  endif
  return [len(tag), Plain('')]
enddef

def Entity(rest: string): list<any>
  var m: string = matchstr(rest, '^&\%(#\d\{1,7}\|#[xX]\x\{1,6}\|\a\{2,10}\);')
  if m == ''
    return [0, {}]
  endif
  var name: string = m[1 : -2]
  var ch: string
  if name =~ '^#[xX]'
    ch = nr2char(str2nr(name[2 :], 16))
  elseif name =~ '^#'
    ch = nr2char(str2nr(name[1 :]))
  elseif has_key(ENTITIES, name)
    ch = ENTITIES[name]
  else
    return [0, {}]
  endif
  return [len(m), Plain(ch)]
enddef

def BareUrl(rest: string, prev: string): list<any>
  if prev != '' && prev !~ '[[:space:](*_~]'
    return [0, {}]
  endif
  var m: string = matchstr(rest, '^https\=://[^[:space:]<>]\+')
  m = substitute(m, '[.,:;!?"'')*_~]\+$', '', '')
  if m == '' || m =~ '://$'
    return [0, {}]
  endif
  return [len(m), {t: m, p: [[0, len(m), 'link', m]]}]
enddef

# Parse [label](url), [label][ref], [label][] or [label] at the start of rest.
# Returns {label, url, len} or {} when it is not a link.
def ParseLink(rest: string, ctx: dict<any>): dict<any>
  var depth: number = 0
  var k: number = 0
  var n: number = len(rest)
  while k < n
    var ch: string = ByteAt(rest, k)
    if ch == '\'
      k += 2
      continue
    elseif ch == '`'
      var run: string = matchstr(rest, '^`\+', k)
      var e: number = stridx(rest, run, k + len(run))
      k = e < 0 ? k + len(run) : e + len(run)
      continue
    elseif ch == '['
      depth += 1
    elseif ch == ']'
      depth -= 1
      if depth == 0
        break
      endif
    endif
    k += 1
  endwhile
  if k >= n
    return {}
  endif
  var label: string = strpart(rest, 1, k - 1)
  var after: string = strpart(rest, k + 1)

  if ByteAt(after, 0) == '('
    var d: number = 0
    var q: number = 0
    while q < len(after)
      var ch: string = ByteAt(after, q)
      if ch == '\'
        q += 2
        continue
      elseif ch == '('
        d += 1
      elseif ch == ')'
        d -= 1
        if d == 0
          break
        endif
      endif
      q += 1
    endwhile
    if q >= len(after)
      return {}
    endif
    var inside: string = trim(strpart(after, 1, q - 1))
    var url: string = inside =~ '^<' ? matchstr(inside, '^<\zs[^>]*') : matchstr(inside, '^\S*')
    return {label: label, url: url, len: k + 2 + q}
  endif

  if after =~ '^\[[^\]]*\]'
    var ref: string = matchstr(after, '^\[\zs[^\]]*\ze\]')
    var key: string = RefKey(ref == '' ? label : ref)
    if has_key(ctx.refs, key)
      return {label: label, url: ctx.refs[key], len: k + 3 + len(ref)}
    endif
    return {}
  endif

  var key: string = RefKey(label)
  if label != '' && has_key(ctx.refs, key)
    return {label: label, url: ctx.refs[key], len: k + 1}
  endif
  return {}
enddef
