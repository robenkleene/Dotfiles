" Stand in for `system()` in Vim only, which writes `{input}` to a file in the
" session temp directory and so fails (`E484`) when the system clean up
" temporary files (most likely to happen if Vim has been running a long time).
" `job_start()` writes `a:text` on a pipe instead, so no temp file is
" involved. Delete this and call `system()` everywhere once Vim handles a
" reaped temp directory
function! auto#SystemPipe(cmd, text) abort
  " - `expand()` because a list `{command}` runs without a shell, so nothing
  "   else expands the `~` in `a:cmd`
  " - `'stoponexit': ''` because jobs are otherwise killed when Vim exits,
  "   which would drop a yank immediately followed by `:q`
  let l:job = job_start([expand(a:cmd)], {'in_io': 'pipe', 'out_io': 'null', 'err_io': 'null', 'stoponexit': ''})
  call ch_sendraw(l:job, a:text)
  " `ch_close_in()` sends the `EOF` that a command reading `stdin` (e.g., `tmux
  " loadb -`) waits for
  call ch_close_in(l:job)
endfunction

function! auto#MakeShebangFilesExecutable() abort
  if match(getline(1), '^\#!') == 0
    if match(getfperm(expand('%:p')), 'x') == -1
      !chmod +x "%"
    endif
  endif
endfunction

function! auto#HighlightInactiveWindows() abort
  if &background ==# 'light'
    highlight NormalNC guifg=#444444 ctermfg=238 guibg=#e4e4e4 ctermbg=254
  else
    highlight NormalNC guifg=#bcbcbc ctermfg=250 guibg=#303030 ctermbg=236
  endif
  " A duller version of the terminal cursor color (`#00BB00` with `#FFFFFF`
  " text)
  highlight InactiveCursor guifg=#FFFFFF ctermfg=7 guibg=#5F8700 ctermbg=64
endfunction

" Highlight the character under the cursor in the window `a:winid`, the
" length is the character's byte count so multibyte characters are covered
function! auto#MarkInactiveCursor(winid) abort
  call auto#UnmarkInactiveCursor(a:winid)
  let l:pos = getcurpos(a:winid)
  let l:line = get(getbufline(winbufnr(a:winid), l:pos[1]), 0, '')
  let l:len = max([1, strlen(matchstr(l:line, '\%' . l:pos[2] . 'c.'))])
  let l:id = matchaddpos('InactiveCursor', [[l:pos[1], l:pos[2], l:len]], 10,
        \ -1, {'window': a:winid})
  call setwinvar(a:winid, 'inactive_cursor_match', l:id)
endfunction

function! auto#UnmarkInactiveCursor(winid) abort
  let l:id = getwinvar(a:winid, 'inactive_cursor_match', -1)
  if l:id != -1
    silent! call matchdelete(l:id, a:winid)
    call setwinvar(a:winid, 'inactive_cursor_match', -1)
  endif
endfunction

" - `Comment`: Secondary text, light grey on a dark background and dark grey on
"   a light background
" - `Delimiter`: Punctuation, a middle grey
" - `Special`: The blue from the Ghostty theme (`palette = 4=#5FAFFF`),
"   `ctermfg=4` uses palette 4 directly
function! auto#HighlightText() abort
  if &background ==# 'light'
    highlight Comment guifg=#585858 ctermfg=240 guibg=NONE ctermbg=NONE
  else
    highlight Comment guifg=#B2B2B2 ctermfg=249 guibg=NONE ctermbg=NONE
  endif
  highlight Delimiter guifg=#8B8680 ctermfg=244 guibg=NONE ctermbg=NONE
  highlight Special guifg=#5FAFFF ctermfg=4 guibg=NONE ctermbg=NONE
  if has('nvim')
    " `@punctuation.special` otherwise falls back to `Special`
    for l:group in ['@punctuation.delimiter', '@punctuation.bracket',
          \ '@punctuation.special']
      execute 'highlight! link' l:group 'Delimiter'
    endfor
  endif
  call auto#HighlightMarkdown()
endfunction

" Markdown delimiters, the punctuation around text (e.g., header markers,
" backticks, link brackets), and URLs use `Delimiter`. Content, including
" markers that stand on their own (e.g., list markers, checkboxes, rules), and
" code use `Comment`. Link text uses `Special`.
function! auto#HighlightMarkdown() abort
  for l:group in ['markdownHeadingDelimiter', 'markdownCodeDelimiter',
        \ 'markdownLinkDelimiter', 'markdownLinkTextDelimiter',
        \ 'markdownUrlDelimiter', 'markdownUrlTitleDelimiter',
        \ 'markdownItalicDelimiter', 'markdownBoldDelimiter',
        \ 'markdownBoldItalicDelimiter', 'markdownStrikeDelimiter',
        \ 'markdownUrl']
    execute 'highlight! link' l:group 'Delimiter'
  endfor
  for l:group in ['markdownListMarker', 'markdownCheckbox', 'markdownRule',
        \ 'markdownBlockquote', 'markdownCode', 'markdownCodeBlock']
    execute 'highlight! link' l:group 'Comment'
  endfor
  for l:group in ['markdownLinkText', 'markdownUrlTitle', 'markdownId',
        \ 'markdownIdDeclaration']
    execute 'highlight! link' l:group 'Special'
  endfor
  if has('nvim')
    " `@punctuation` captures (e.g., from `queries/markdown/highlights.scm` and
    " `queries/markdown_inline/highlights.scm`) already use `Delimiter` from
    " `auto#HighlightText()`, `@markup.rule` and `@markup.quote.marker` come
    " from `after/queries/markdown/highlights.scm`
    for l:group in ['@markup.heading.marker.markdown',
          \ '@markup.link.url.markdown', '@markup.link.url.markdown_inline']
      execute 'highlight! link' l:group 'Delimiter'
    endfor
    for l:group in ['@markup.list.markdown', '@markup.list.checked.markdown',
          \ '@markup.list.unchecked.markdown', '@markup.rule.markdown',
          \ '@markup.quote.marker.markdown', '@markup.raw.markdown_inline',
          \ '@markup.raw.block.markdown']
      execute 'highlight! link' l:group 'Comment'
    endfor
    for l:group in ['@markup.link.markdown_inline', '@markup.link.label.markdown',
          \ '@markup.link.label.markdown_inline']
      execute 'highlight! link' l:group 'Special'
    endfor
  endif
endfunction
