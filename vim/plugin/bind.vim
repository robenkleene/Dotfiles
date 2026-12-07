nnoremap Y y$

" Yank the entire buffer without a trailing newline, then quit
" Uses a real yank (not setreg) so `TextYankPost` fires with `v:event`
" `lazyredraw` suppresses the visual selection flash
function! s:YankBufferAndQuit()
  set lazyredraw
  silent keepj normal! gg0vG$y
  q!
endfunction
nnoremap <silent> ZD :call <SID>YankBufferAndQuit()<CR>

" Instead of using these custom bindings for working with the quickfix list
" quickly, use the corresponding fuzzy finders, which allow going through the
" list with one key stroke in a more conventional way.
" Add `zv` to quickfix bindings to show the cursor line, because these
" bindings don't respect the `foldopen` option
" (This solution is from `unimpaired`)
"nnoremap <silent><expr> <M-p> len(getqflist()) ? ":cprev<CR>zv" : len(argv()) > 1 ? ":prev<CR>" : ":bprev<CR>"
"nnoremap <silent><expr> <M-n> len(getqflist()) ? ":cnext<CR>zv" : len(argv()) > 1 ? ":next<CR>" : ":bnext<CR>"
"nnoremap <silent> <leader>q :call bind#ToggleQuickfixList()<CR>

" Visual Star
" This is the default in Neovim, but the default implementation doesn't handle
" selections that include `/` correctly
vnoremap <silent> * :call setreg("/",
    \ substitute(bind#GetSelectedText(),
    \ '\_s\+',
    \ '\\_s\\+', 'g')
    \ )<Cr>n

vnoremap <silent> # :call setreg("/", 
    \ substitute(bind#GetSelectedText(),
    \ '\_s\+',
    \ '\\_s\\+', 'g')
    \ )<Bar>let v:searchforward = 0<Cr>n

" Move by display line
" When preceeded with a number, use the normal binding (e.g., `4j` will jump
" down four wrapped lines)
nnoremap <expr> k (v:count == 0 ? 'gk' : 'k')
nnoremap <expr> j (v:count == 0 ? 'gj' : 'j')
nnoremap <expr> <silent> <Up> (v:count == 0 ? 'gk' : 'k')
nnoremap <expr> <silent> <Down> (v:count == 0 ? 'gj' : 'j')
" `xnoremap` only applies to visual mode, whereas `vnoremap` applies to both
" visual mode and select mode. Select mode will mess with filling out snippet
" stops.
xnoremap <expr> k (v:count == 0 ? 'gk' : 'k')
xnoremap <expr> j (v:count == 0 ? 'gj' : 'j')
xnoremap <expr> <silent> <Up> (v:count == 0 ? 'gk' : 'k')
xnoremap <expr> <silent> <Down> (v:count == 0 ? 'gj' : 'j')

" Unimpaired conflict markers
nnoremap <silent> [n :<C-U>call bind#Context(1)<CR>
onoremap <silent> [n :<C-U>call bind#ContextMotion(1)<CR>
xnoremap <silent> [n :<C-U>exe 'normal! gv'<Bar>call bind#Context(1)<CR>
nnoremap <silent> ]n :<C-U>call bind#Context(0)<CR>
xnoremap <silent> ]n :<C-U>exe 'normal! gv'<Bar>call bind#Context(0)<CR>
onoremap <silent> ]n :<C-U>call bind#ContextMotion(0)<CR>

" Conflict diff
nnoremap gCo <Cmd>call bind#ConflictOpen()<CR>
nnoremap gCc <Cmd>call bind#ConflictClose()<CR>
command! ConflictOpen call bind#ConflictOpen()
command! ConflictClose call bind#ConflictClose()

" Clean history
cnoremap <C-X><C-P> <C-\>ebind#FixPreviousCommand()<CR>

" Clicking an inactive window only focuses it, instead of also moving the
" cursor to the click
nnoremap <expr> <LeftMouse> bind#LeftMouse()
inoremap <expr> <LeftMouse> bind#LeftMouse()
