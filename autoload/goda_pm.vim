" goda-pm.vim - a plugin manager for Vim/Neovim on goda.vim, the successor
" of dpp.vim.
"
" The startup needs none of the binary: goda_pm#min#load_state() sources the
" state. The binary (the user's own build of a configuration, see the
" README) makes the state (goda_pm#make_state()) and has the exts
" (goda_pm#sync_ext_action()). Only those start it, so goda.vim is needed
" only by them.

" The version of this Vim script that the binary goes with (ScriptVersion of
" its Go side): goda.vim refuses a binary of another one, and says to build
" it again. An update builds the binary again anyway (its sources are newer:
" goda#outdated()), so it is bumped with ScriptVersion only when an older
" binary would go wrong without saying so: a request or a function of this
" script whose arguments or results changed, or a function removed. A new
" method needs no bump: an older binary says "unknown method".
let s:version = #{version: 2, module: 'github.com/Shougo/goda-pm.vim'}

" The calls that are waited for (goda_pm#_done()), by id.
let s:results = {}
" The calls the binary runs, by id: a build waits for them.
let s:running = {}
" What waits for the running calls: "build" (the binary of goda-pm) or
" "rebuild" (goda#rebuild() of every plugin), or "".
let s:waits = ''
let s:next_id = 0

" ---------------------------------------------------------------------------
" Setup

" The setup of the binary, made when it is needed: goda_pm#source() and the
" lazy loading do not need goda.vim.
function! s:goda() abort
  if !exists('s:configured')
    " goda#rebuild() builds it with s:build().
    let s:configured = goda#configured#new('pm',
          \ extend(#{rebuild: function('s:build')}, s:version))
  endif
  return s:configured
endfunction

" Build the user's configuration (a Go module in g:goda_pm#config_dir) with
" goda#build(): with the plugins installed (g:goda#workspace). The running
" binary is stopped, and the new one starts with the next request. When the
" build fails, the previous binary keeps running.
"
" While the binary runs an action or makes the state (a hook_post_update of
" the installer builds it, say), the build waits for them: it would stop the
" binary in the middle of them.
function! s:build() abort
  if !empty(s:running) && goda#is_running('pm')
    if s:waits ==# ''
      let s:waits = 'build'
    endif
    echomsg 'goda-pm: the build waits for the running actions'
    return
  endif
  let s:running = {}
  call s:goda().build()
endfunction

" Deprecated: goda#rebuild('pm') (goda.vim 0.20.0 or later) builds it.
function! goda_pm#build() abort
  call s:register()
  if exists('*goda#rebuild')
    call goda#rebuild('pm')
  else
    call s:build()
    call s:goda().register()
  endif
endfunction

" Build the binaries of the plugins again with goda#rebuild() of goda.vim,
" once the calls running are done: the installer calls it after an update,
" in its action (and the binary of goda-pm is one of them).
"
" With goda#rebuild_async() (goda.vim 0.22.0), the go commands run in the
" background at once, and only the binaries built are put in place after
" them: that of goda-pm once the calls running are done (s:build()).
function! goda_pm#_rebuild() abort
  if !exists('*goda#rebuild')
    return
  endif
  call s:register()
  if exists('*goda#rebuild_async')
    call goda#rebuild_async()
    return
  endif
  if !empty(s:running) && goda#is_running('pm')
    let s:waits = 'rebuild'
    return
  endif
  call goda#rebuild()
endfunction

function! s:waited(what, ...) abort
  try
    if a:what ==# 'rebuild'
      call goda#rebuild()
    else
      call s:build()
      call s:goda().register()
    endif
  catch
    call goda_pm#util#_error(v:exception)
  endtry
endfunction

" Register the binary with goda.vim: not when this script is loaded, for
" goda_pm#source() and the lazy loading do not need goda.vim.
function! s:register() abort
  if !exists('s:registered')
    call s:goda().register()
    let s:registered = v:true
  endif
endfunction

" Is there no binary, or are its sources newer (goda#outdated() of goda.vim:
" the configuration and the plugins it was built with), or is the
" configuration newer (a binary built before goda.vim said what it was
" built from)? Not with g:goda_pm#binary: that one is built by the user.
" Asked before each action, not only when the binary starts (as goda.vim
" does): the configuration edited in this Vim is built.
function! s:needs_build() abort
  if exists('g:goda_pm#binary') || !isdirectory(s:goda().config_dir())
    return v:false
  endif
  let bin_time = getftime(s:goda().binary())
  if bin_time < 0
    return v:true
  endif
  try
    if goda#outdated(s:goda().binary())
      return v:true
    endif
  catch /^Vim\%((\a\+)\)\=:E117:/
    " (An older goda.vim: the configuration only.)
  endtry
  for file in globpath(s:goda().config_dir(), '*.go', v:true, v:true)
        \ + globpath(s:goda().config_dir(), 'go.mod', v:true, v:true)
    if getftime(file) > bin_time
      return v:true
    endif
  endfor
  return v:false
endfunction

function! s:prepare() abort
  if !exists('g:goda_pm') || !has_key(g:goda_pm, '_state_version')
    call goda_pm#min#_init()
  endif
  if g:goda_pm._is_sudo
    throw 'goda-pm: it is disabled in sudo'
  endif
  if s:needs_build()
    call s:build()
    call s:goda().register()
  endif
  call s:register()
endfunction

" Call the method of the binary in the background: it gives back with
" goda_pm#_done() the id this returns.
function! s:call(method, args) abort
  let s:next_id += 1
  let id = s:next_id
  let s:running[id] = 1
  try
    call call('goda#notify', ['pm', a:method] + a:args + [id])
  catch
    call remove(s:running, id)
    throw v:exception
  endtry
  return id
endfunction

" Wait for the call id, and give its result.
function! s:wait(id) abort
  let s:results[a:id] = v:null
  while s:results[a:id] is v:null
    if !goda#is_running('pm')
      " It is gone (stopped, or it crashed) without an answer.
      call remove(s:results, a:id)
      if has_key(s:running, a:id)
        call remove(s:running, a:id)
      endif
      throw 'goda-pm: the binary exited before it was done (see goda#log())'
    endif
    sleep 10m
  endwhile
  let [result, error] = remove(s:results, a:id)
  if error !=# ''
    throw error
  endif
  return result
endfunction

" The binary tells the call id is done.
function! goda_pm#_done(id, result, error) abort
  if has_key(s:running, a:id)
    call remove(s:running, a:id)
  endif
  if s:waits !=# '' && empty(s:running)
    " Not in the call of the binary: the build stops it.
    call timer_start(0, function('s:waited', [s:waits]))
    let s:waits = ''
  endif
  if has_key(s:results, a:id)
    let s:results[a:id] = [a:result, a:error]
  elseif a:error !=# ''
    call goda_pm#util#_error(a:error)
  endif
endfunction

" ---------------------------------------------------------------------------
" API (that of dpp.vim)

function goda_pm#get(name = '') abort
  return !'g:goda_pm'->exists() || !g:goda_pm->has_key('state')
        \ ? {}
        \ : a:name ==# ''
        \ ? g:goda_pm.state.plugins->copy()
        \ : g:goda_pm.state.plugins->get(a:name, {})
endfunction

function goda_pm#source(plugins = [], function_prefix = '') abort
  const plugins_val = a:plugins->empty() && 'g:goda_pm'->exists()
        \ ? g:goda_pm.state.plugins->values()
        \ : a:plugins
  return goda_pm#source#_source(plugins_val, a:function_prefix)
endfunction

function! s:check_initialized() abort
  if !'g:goda_pm'->exists()
        \ || !g:goda_pm.settings->has_key('base_path')
    call goda_pm#util#_error('goda-pm.vim is not initialized yet.')
    call goda_pm#util#_error(
          \ 'Please check goda_pm#min#load_state() is called.')
    return 1
  endif
endfunction

" Run the action of the ext, and give its result.
function goda_pm#sync_ext_action(ext_name, action_name, action_params = {}) abort
  if s:check_initialized()
    return
  endif
  try
    call s:prepare()
    return s:wait(s:call('extAction',
          \ [a:ext_name, a:action_name, a:action_params]))
  catch
    call goda_pm#util#_error(v:exception)
  endtry
endfunction

" Run the action of the ext in the background.
function goda_pm#async_ext_action(ext_name, action_name, action_params = {}) abort
  if s:check_initialized()
    return
  endif
  try
    call s:prepare()
    call s:call('extAction', [a:ext_name, a:action_name, a:action_params])
  catch
    call goda_pm#util#_error(v:exception)
  endtry
endfunction

" Make the state in the background ("User GodaPm:makeStatePost" when it is
" done). It builds the configuration first when it is newer than the
" binary.
function goda_pm#make_state(base_path = '', name = '', extra_args = {}) abort
  return s:make_state(a:base_path, a:name, a:extra_args, v:false)
endfunction

" Make the state, and wait for it.
function goda_pm#make_state_sync(base_path = '', name = '', extra_args = {}) abort
  return s:make_state(a:base_path, a:name, a:extra_args, v:true)
endfunction

function! s:make_state(base_path, name, extra_args, sync) abort
  if !'g:goda_pm'->exists() || !has_key(g:goda_pm, '_state_version')
    call goda_pm#min#_init()
  endif
  const base_path = (a:base_path ==# ''
        \ ? g:goda_pm.settings->get('base_path', '') : a:base_path)
        \ ->goda_pm#util#_expand()
  const name = a:name ==# '' ? goda_pm#util#_get_name() : a:name
  const extra_args = a:extra_args->empty()
        \ ? g:goda_pm.settings->get('extra_args', {}) : a:extra_args

  if base_path ==# ''
    call goda_pm#util#_error('goda_pm#make_state() base_path is empty.')
    return 1
  endif

  let g:goda_pm.settings.base_path = base_path
  let g:goda_pm.settings.name = name
  let g:goda_pm.settings.config_dir = exists('g:goda_pm#binary')
        \ ? '' : s:goda().config_dir()

  try
    call s:prepare()

    " Remove old state files
    call goda_pm#util#_clear_state(name)

    const id = s:call('makeState', [#{
          \   base_path: base_path,
          \   name: name,
          \   extra_args: extra_args,
          \ }])
    if a:sync
      call s:wait(id)
    endif
  catch
    call goda_pm#util#_error(v:exception)
    return 1
  endtry
endfunction

function goda_pm#clear_state(name = '') abort
  const name_val = a:name ==# '' ? goda_pm#util#_get_name() : a:name
  call goda_pm#util#_clear_state(name_val)
endfunction

function goda_pm#check_files(base_path = '', name = '') abort
  const has_goda_pm = 'g:goda_pm'->exists()
  const base_path_val = a:base_path ==# ''
        \ ? (has_goda_pm ? g:goda_pm.settings->get('base_path', '') : '')
        \ : a:base_path
  const name_val = a:name ==# '' ? goda_pm#util#_get_name() : a:name
  return goda_pm#util#_check_files(base_path_val, name_val)
endfunction

function goda_pm#check_clean() abort
  return goda_pm#util#_check_clean()
endfunction

" The exts of the binary and their actions: {ext: [action]}.
function goda_pm#exts() abort
  call s:prepare()
  return goda#request('pm', 'exts')
endfunction

" Highlight the Vim script and the Lua of the hooks of the TOML file of the
" buffer: autocmd BufRead *.toml call goda_pm#toml_syntax()
function goda_pm#toml_syntax() abort
  if has('nvim') && ':TSBufDisable'->exists()
    TSBufDisable highlight
  endif

  syntax clear

  unlet! b:current_syntax
  runtime! syntax/toml.vim

  unlet! b:current_syntax
  silent! syntax include @tomlVim syntax/vim.vim
  syntax region tomlVim matchgroup=tomlString
        \ start=+\<[[:alnum:]_][[:alnum:]_-]*\s*=\s*\z('''\|"""\)+
        \ end=+\z1+ contains=@tomlVim keepend

  unlet! b:current_syntax
  silent! syntax include @tomlLua syntax/lua.vim
  syntax region tomlLua matchgroup=tomlString
        \ start=+\<lua_\w*\s*=\s*\z('''\|"""\)+
        \ end=+\z1+ contains=@tomlLua keepend

  unlet! b:current_syntax
  silent! syntax include @tomlLuaFtplugin syntax/lua.vim
  syntax region tomlLuaFtplugin matchgroup=tomlString
        \ start=+\<\[\%(plugins\.\)\?ftplugin\]\n
        \\<lua_\w*\s*=\s*\z('''\|"""\)+
        \ end=+\z1+ contains=@tomlLuaFtplugin keepend

  unlet! b:current_syntax
  silent! syntax include @tomlVimFtplugin syntax/vim.vim
  syntax region tomlVimFtplugin matchgroup=tomlString
        \ start=+\<\[\%(plugins\.\)\?ftplugin\]\n
        \[[:alnum:]_-]*\s*=\s*\z('''\|"""\)+
        \ end=+\z1+ contains=@tomlVimFtplugin keepend
endfunction
