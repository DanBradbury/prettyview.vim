vim9script
# Write the rendering of a markdown file to a text file (and its props to
# <output>.props), for eyeballing renderer changes.
# Usage: vim -u NONE -N -es -S test/dump.vim -- input.md output.txt [width]

execute 'set runtimepath^=' .. fnameescape(expand('<sfile>:p:h:h'))
import autoload 'prettyview/render.vim'

var args: list<string> = argv()
var out: list<dict<any>> = render.Render(readfile(args[0]), str2nr(get(args, 2, '100')))
writefile(mapnew(out, (_, l) => l.t), args[1])
writefile(mapnew(out, (_, l) => string(l.s) .. ' ' .. string(l.p)), args[1] .. '.props')
qa!
