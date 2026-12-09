" Bootstrap vim-plug
if empty(glob("~/.vim/autoload/plug.vim"))
  execute '!curl -fLo ~/.vim/autoload/plug.vim --create-dirs https://raw.github.com/junegunn/vim-plug/master/plug.vim'
endif

call plug#begin('~/.vim/plugged')
Plug 'tpope/vim-commentary', { 'on': '<Plug>Commentary' }
" The built in `:Man` command uses `-complete=shellcmd`
" This needs to be loaded before `vim-sensible` to prevent sensible from
" loading the builtin `:Man` first
Plug 'vim-utils/vim-man'
Plug 'tpope/vim-repeat'
Plug 'tpope/vim-sensible'
Plug 'tpope/vim-surround'
Plug 'tpope/vim-vinegar'
" `editorconfig` is conflicting with `foldmethod=indent`
Plug 'editorconfig/editorconfig-vim'
" `peekaboo` causes too many visual bugs, it's also annoying in the most
" common case
" (pasting from `"` register), and it doesn't support the command line.
" Plug 'junegunn/vim-peekaboo'
" Use for visual selection, then `ga*,` which will align comma-delimited data
" into columns. The built-in version of `column` on macOS can't do this.
Plug 'junegunn/vim-easy-align'
" Me
Plug 'robenkleene/dirstack.vim'
Plug 'robenkleene/gotodiff.vim'
Plug 'robenkleene/gyank.vim'
Plug 'robenkleene/mash.vim'
Plug 'robenkleene/veep.vim'
" Snippets
Plug 'hrsh7th/vim-vsnip'
Plug 'hrsh7th/vim-vsnip-integ'
Plug 'prabirshrestha/asyncomplete.vim'
" Languages
Plug 'bfrg/vim-c-cpp-modern', { 'for': [ 'c', 'cpp' ] }
Plug 'keith/swift.vim', { 'for': 'swift' }
Plug 'tpope/vim-markdown', { 'for': 'markdown' }
Plug 'vim-ruby/vim-ruby', { 'for': 'ruby' }
Plug 'leafgarland/typescript-vim', { 'for': 'typescript' }
Plug 'neoclide/jsonc.vim', { 'for': 'json' }
call plug#end()

" Install missing plugins
autocmd VimEnter *
  \  if len(filter(values(g:plugs), '!isdirectory(v:val.dir)'))
  \|   PlugInstall --sync | q
  \| endif

set background=dark
colorscheme lunaperche

" Needs to happen before bindings are set
let mapleader="\<Space>"

if filereadable(expand('~/.vimrc_local.vim'))
  source $HOME/.vimrc_local.vim
endif

if !has('nvim')
  " Always clear the previous search (Neovim seems to do this by default)
  nohlsearch
endif

if !has('nvim')
  " Fix dragging to resize windows with the mouse, this works by default in
  " Neovim
  if has("mouse_sgr")
      set ttymouse=sgr
  else
      set ttymouse=xterm2
  end
endif

if !has('nvim') && &term =~# '^\%(screen\|tmux\)'
  " Enable bracketed paste in `tmux`, Vim only enables it for `xterm` `TERM`s
  " (Neovim enables it everywhere)
  " Without this, in a remote session with Vim in `tmux` and `<S-v>` won't do
  " a bracketed paste
  let &t_BE = "\e[?2004h"
  let &t_BD = "\e[?2004l"
  exec "set t_PS=\e[200~"
  exec "set t_PE=\e[201~"
endif
