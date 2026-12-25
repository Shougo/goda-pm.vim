" The end-to-end scenario, as a vimrc: $GODA_PM_PHASE is its phase.
" Failures go to $GODA_PM_RESULT; it says "ok" at the end.
"
"   make:    there is no state; make it.
"   install: start with the state; install the plugins.
"   update:  start with the state; the plugins are loaded; update them.
"   updated: start with the state the update made.

set nocompatible
set encoding=utf-8
set nomore
let s:errors = []
let s:phase = $GODA_PM_PHASE

execute 'set runtimepath^=' . fnameescape($GODA_VIM_DIR)
execute 'set runtimepath^=' . fnameescape($GODA_PM_DIR)
execute 'set runtimepath^=' . fnameescape($GODA_PM_EXT_LAZY_DIR)
let g:goda_pm#binary = $GODA_PM_BINARY
let g:goda_pm#config_dir = $GODA_PM_CONFIG_DIR
let s:base = $GODA_PM_BASE

function! s:check(name, got, want) abort
  if a:got !=# a:want
    call add(s:errors, printf('%s: got %s, want %s', a:name, string(a:got), string(a:want)))
  endif
endfunction

let g:make_state_post = 0
let g:update_done = 0
augroup test
  autocmd!
  autocmd User GodaPm:makeStatePost let g:make_state_post += 1
  autocmd User GodaPm:ext:installer:updateDone let g:update_done += 1
augroup END

let s:load_state = goda_pm#min#load_state(s:base)

filetype plugin indent on

function! s:names(plugins) abort
  return sort(map(copy(a:plugins), 'v:val.name'))
endfunction

" The file of the help {tag}.
function! s:help(tag) abort
  try
    execute 'help' a:tag
    let file = expand('%:t')
    helpclose
    return file
  catch
    return v:exception
  endtry
endfunction

function! s:make() abort
  call s:check('load_state', s:load_state, 1)
  call goda_pm#make_state_sync()
  call s:check('make_state_post', g:make_state_post, 1)
  call s:check('startup.vim', filereadable(s:base . '/' . goda_pm#util#_get_name() . '/startup.vim'), 1)
endfunction

function! s:install() abort
  call s:check('load_state', s:load_state, 0)
  let not_installed = s:names(goda_pm#sync_ext_action('installer', 'getNotInstalled'))
  call s:check('not installed', not_installed, ['dep.vim', 'foo.vim', 'http-plugin', 'lazy-cmd.vim',
        \ 'lazy-event.vim', 'lazy-ft.vim', 'lazy-func.vim', 'lazy-if.vim', 'lazy-lua.vim', 'lazy-map.vim',
        \ 'lazy-on-source.vim', 'lazy-path.vim', 'lazy-root.vim', 'merged.vim', 'skipped.vim'])
  call goda_pm#sync_ext_action('installer', 'install')
  call s:check('update_done', g:update_done, 1)
  call s:check('installed', goda_pm#sync_ext_action('installer', 'getNotInstalled'), [])
  call s:check('failed', goda_pm#sync_ext_action('installer', 'getFailed'), [])
  " The merged plugins are installed: the state is made again.
  call s:check('make_state_post after install', g:make_state_post, 1)
  " Installed now: their hook_add ran (not at startup: they were not
  " installed), before hook_post_update, which may use what it sets.
  call s:check('hook_add before hook_post_update', [get(g:, 'post_update_foo'),
        \ get(g:, 'post_update_hook_add')], [1, 1])
  call s:check('hook_add of hooks_file at install', get(g:, 'merged_hook_add'), 1)
  call s:check('installer log', filereadable($GODA_PM_FILES . '/installer.log'), 1)
endfunction

function! s:update() abort
  call s:check('load_state', s:load_state, 0)
  call s:check('inline vimrc', get(g:, 'inline_vimrc'), 1)
  call s:check('hook_add', get(g:, 'hook_add_foo'), 1)
  " Run by startup.vim: not in the state.
  call s:check('no hook_add in the state', has_key(goda_pm#get('foo.vim'), 'hook_add'), 0)
  call s:check('hook_add of hooks_file', get(g:, 'merged_hook_add'), 1)
  call s:check('foo loaded', get(g:, 'foo_version'), 1)
  call s:check('merged autoload', merged#hello(), 'merged')
  call s:check('http plugin', get(g:, 'http_plugin'), 1)
  call s:check('local plugin', get(g:, 'local_plugin'), 1)
  call s:check('ignored local plugin', exists('g:ignored'), 0)
  call s:check('local overrides', [get(g:, 'bar_local'), exists('g:bar_remote')], [1, 0])
  call s:check('local path', goda_pm#get('bar.vim').path, $GODA_PM_LOCAL->substitute('\\', '/', 'g') . '/bar.vim')
  call s:check('local url', goda_pm#get('bar.vim').url, 'https://example.com/test/bar.vim.git')
  call s:check('if', exists('g:skipped'), 0)
  call s:check('goda#workspace', map(copy(g:goda#workspace), 'fnamemodify(v:val, ":t")'), ['merged.vim'])
  call s:check('help', s:help('foo'), 'foo.txt')
  call s:check('help of a merged plugin', s:help('merged.vim'), 'merged.txt')
  call s:check('help of a README', s:help('lazy-func.vim-Usage'), 'README.md')
  call s:check('check_files', goda_pm#check_files(), [])
  " A hook that fails gives its error (to the installer, which logs it).
  silent! let s:hook_error = goda_pm#util#_execute_hook({}, 'hook_test', 'test', 'throw "boom"')
  call s:check('hook error', s:hook_error =~# '^boom (', v:true)
  call s:check('hook no error', goda_pm#util#_execute_hook({}, 'hook_test', 'test', 'let g:hook_ok = 1'), '')
  new
  call goda_pm#toml_syntax()
  call s:check('toml_syntax', synIDtrans(hlID('tomlVim')) >= 0 && execute('syntax list tomlVim') =~# 'tomlVim', v:true)
  close
  call s:check('check_clean', goda_pm#check_clean(), [])
  call s:check('get', sort(keys(goda_pm#get())), ['bar.vim', 'dep.vim', 'foo.vim', 'http-plugin',
        \ 'lazy-cmd.vim', 'lazy-event.vim', 'lazy-ft.vim', 'lazy-func.vim', 'lazy-if.vim', 'lazy-lua.vim',
        \ 'lazy-map.vim', 'lazy-on-source.vim', 'lazy-path.vim', 'lazy-root.vim', 'local.vim',
        \ 'merged.vim', 'skipped.vim'])

  " Lazy loading.
  call s:check('dummy command', exists(':LazyCmd'), 2)
  call s:check('depends not loaded', exists('g:dep_loaded'), 0)
  LazyCmd
  call s:check('on_cmd', get(g:, 'lazy_cmd'), 1)
  call s:check('depends', get(g:, 'dep_loaded'), 1)
  call s:check('hook_source', get(g:, 'lazy_cmd_source'), 1)
  call s:check('hook_post_source', get(g:, 'lazy_cmd_post_source'), 1)
  call s:check('multiple_hooks', get(g:, 'multiple_source'), 1)
  call s:check('sourced', goda_pm#get('lazy-cmd.vim').sourced, v:true)
  call s:check('on_func', lazy_func#call(), 42)
  call s:check('on_event before', exists('g:lazy_event'), 0)
  doautocmd User LazyEvent
  call s:check('on_event', get(g:, 'lazy_event'), 1)
  call s:check('on_ft before', exists('g:lazy_ft'), 0)
  edit test.mergedft
  call s:check('ftdetect', &filetype, 'mergedft')
  call s:check('on_ft', get(g:, 'lazy_ft'), 1)
  call s:check('ftplugin', get(b:, 'ftplugin_mergedft'), 1)
  call s:check('ftplugin of hooks file', get(b:, 'hooks_ftplugin'), 1)
  " In the merged ftplugin files: not in the state.
  call s:check('no ftplugin in the state',
        \ goda_pm#get()->values()->filter({ _, p -> p->has_key('ftplugin') })->len(), 0)
  " The ftplugin of the plugin sourced for the filetype.
  call s:check('ftplugin of on_ft', get(b:, 'lazy_ftplugin'), 1)
  " Sourced already: nothing changes.
  let rtp = &runtimepath
  call s:check('source again', [goda_pm#source(['lazy-ft.vim']), &runtimepath ==# rtp],
        \ [[], 1])

  " on_map: the dummy mappings are defined at the first SafeState (not
  " before VimEnter, where this runs); the mapping typed is the plugin's.
  doautocmd goda_pm-ext-lazy SafeState
  call s:check('on_map before', [exists('g:lazy_map'),
        \ maparg('<Plug>(lazy-map)', 'n') =~# 'goda_pm#ext#lazy#_on_map'], [0, 1])
  call feedkeys("\<Plug>(lazy-map)", 'x')
  call s:check('on_map', [get(g:, 'lazy_map'), get(g:, 'lazy_map_called')], [1, 1])

  " on_path, and on_source of the plugin sourced.
  call s:check('on_path before', [exists('g:lazy_path'), exists('g:lazy_on_source')], [0, 0])
  edit test.lazypath
  call s:check('on_path', get(g:, 'lazy_path'), 1)
  call s:check('on_source', get(g:, 'lazy_on_source'), 1)

  " on_if: evaluated at the default events.
  call s:check('on_if false', exists('g:lazy_if'), 0)
  let g:lazy_if_on = 1
  edit test2.txt
  call s:check('on_if', get(g:, 'lazy_if'), 1)

  " on_root: a directory with the marker, or under it.
  call s:check('on_root before', exists('g:lazy_root'), 0)
  let cwd = getcwd()
  execute 'cd' fnameescape($GODA_PM_FILES . '/root/sub')
  call s:check('on_root', get(g:, 'lazy_root'), 1)
  execute 'cd' fnameescape(cwd)

  " on_lua: require() of the module (Neovim).
  if has('nvim')
    call s:check('on_lua', luaeval("require('lazy_lua').value"), 42)
  endif

  if has('nvim')
    call s:check('lua get', luaeval("require('goda_pm').get('foo.vim').name"), 'foo.vim')
    call s:check('lua check_clean', luaeval("#require('goda_pm').check_clean()"), 0)
  endif

  " Update: foo.vim has a new commit.
  call s:check('exts', goda_pm#exts().installer->index('update') >= 0, v:true)
  " hook_post_update builds goda-pm (goda_pm#build()), and the installer
  " every plugin (goda_pm#_rebuild()): after the update. Another plugin
  " registered with a build, which goda#rebuild() builds.
  let g:test_build = 1
  let g:test_rebuilt = 0
  call goda#register('rebuilt', tempname(),
        \ #{build: {-> execute('let g:test_rebuilt += 1')}, bin: tempname()})
  let bin_time = getftime(g:goda_pm#binary)
  call goda_pm#sync_ext_action('installer', 'update')
  call s:check('update_done', g:update_done, 1)
  " (The build may have restarted the binary already: the log of the
  " installer, not getUpdated.)
  let log = readfile($GODA_PM_FILES . '/installer.log')
  let last = len(log) - 1 - index(reverse(copy(log)), 'Updated plugins:')
  call s:check('updated', log[last + 1 :], ['  foo.vim(1 change)'] + log[last + 2 :])
  call s:check('hook_post_update', get(g:, 'post_update_foo'), 1)
  " In the directory of the plugin, and back.
  call s:check('hook directory', fnamemodify(get(g:, 'post_update_cwd', ''), ':t'), 'foo.vim')
  call s:check('directory back', getcwd() !=# get(g:, 'post_update_cwd', ''), v:true)
  call s:check('messages', execute('messages') =~# '\[goda-pm\] Updated plugins:', v:true)
  call s:check('rollback', filereadable(s:base . '/' . goda_pm#util#_get_name()
        \ . '/rollbacks/latest/rollback.json'), 1)
  " The documents changed: the state is made again.
  call s:check('make_state_post', g:make_state_post, 1)
  call s:check('unknown action', goda_pm#sync_ext_action('installer', 'nope'), 0)

  " The build after the update (and those in the background, with
  " goda#rebuild_async()).
  let waited = 0
  while (execute('messages') !~# 'goda-pm: built'
        \ || exists('*goda#rebuilding') && goda#rebuilding())
        \ && waited < 120000
    sleep 100m
    let waited += 100
  endwhile
  let messages = execute('messages')
  call s:check('build waits', messages =~# 'goda-pm: the build waits for the running actions', 1)
  call s:check('built', messages =~# 'goda-pm: built', 1)
  call s:check('binary replaced', getftime(g:goda_pm#binary) >= bin_time, 1)
  call s:check('new binary', goda_pm#exts().installer->index('update') >= 0, v:true)
  call s:check('rebuilt', g:test_rebuilt, 1)

  " goda_pm#check_clean(): only what is of no plugin.
  let repos = g:goda_pm.settings.base_path . '/repos'
  for dir in ['/example.com/group/sub/deep.vim', '/single/autoload/single',
        \ '/example.com/test/gone.vim']
    call mkdir(repos . dir, 'p')
  endfor
  let g:goda_pm.state.plugins['deep.vim'] =
        \ #{name: 'deep.vim', path: repos . '/example.com/group/sub/deep.vim'}
  let g:goda_pm.state.plugins.single = #{name: 'single', path: repos . '/single'}
  call s:check('check_clean', goda_pm#check_clean()
        \ ->map({_, d -> fnamemodify(d, ':t')}), ['gone.vim'])
  unlet g:goda_pm.state.plugins['deep.vim'] g:goda_pm.state.plugins.single

  " The binary stopped while an action is waited for: an error, no endless
  " wait.
  call timer_start(0, {-> goda#stop('pm')})
  call goda_pm#sync_ext_action('installer', 'checkNotUpdated')
endfunction

function! s:updated() abort
  call s:check('load_state', s:load_state, 0)
  call s:check('updated plugin', get(g:, 'foo_version'), 2)
  call s:check('new help', s:help('foo-new'), 'foo.txt')
  call s:needs_build()
endfunction

" s:needs_build() of goda-pm.vim, asked before each action: with no
" g:goda_pm#binary, the binary is built when there is none, when the
" configuration is newer, or when goda.vim says it is outdated (here a stub
" of goda#outdated(), which says what it was asked). Last: the stub stays.
function! s:needs_build() abort
  runtime autoload/goda.vim
  let g:test_outdated = 0
  let g:test_outdated_asked = []
  " (An autoload function is defined only in a file of its name.)
  let stub = tempname() . '/autoload/goda.vim'
  call mkdir(fnamemodify(stub, ':h'), 'p')
  call writefile(['function! goda#outdated(bin) abort',
        \ '  call add(g:test_outdated_asked, a:bin)',
        \ '  return g:test_outdated',
        \ 'endfunction'], stub)
  execute 'source' fnameescape(stub)
  if empty(getscriptinfo(#{name: 'autoload[/\\]goda_pm\.vim$'}))
    runtime autoload/goda_pm.vim
  endif
  let sid = getscriptinfo(#{name: 'autoload[/\\]goda_pm\.vim$'})[0].sid
  let Needs = function('<SNR>' . sid . '_needs_build')
  let user_bin = g:goda_pm#binary
  unlet g:goda_pm#binary
  try
    let bin = goda#configured#new('pm').binary()
    " (Neovim 0.13 gives stdpath() with slashes on MS-Windows.)
    call s:check('needs_build cache',
          \ stridx(tr(bin, '\', '/'), tr($XDG_CACHE_HOME, '\', '/')), 0)
    call s:check('needs_build none', Needs(), v:true)
    " (Newer than the configuration, in seconds.)
    sleep 1100m
    call mkdir(fnamemodify(bin, ':h'), 'p')
    call writefile(['binary'], bin)
    call s:check('needs_build built', Needs(), v:false)
    call s:check('needs_build asked', g:test_outdated_asked, [bin])
    let g:test_outdated = 1
    call s:check('needs_build outdated', Needs(), v:true)
    let g:test_outdated = 0
    sleep 1100m
    let main = g:goda_pm#config_dir . '/main.go'
    call writefile(readfile(main), main)
    call s:check('needs_build config', Needs(), v:true)
  finally
    let g:goda_pm#binary = user_bin
  endtry
  " Not for the binary of the user.
  call s:check('needs_build user binary', Needs(), v:false)
endfunction

function! s:main() abort
  try
    call call('s:' . s:phase, [])
  catch
    call add(s:errors, 'exception: ' . v:exception . ' at ' . v:throwpoint)
  endtry
  " Nothing in the log either: an error in a notification is only there.
  " (goda.vim not loaded in this phase: no log.)
  if exists('*goda#log')
    call s:check('log', goda#log(), [])
  endif
  if !empty(s:errors)
    let s:errors += ['messages:'] + split(execute('messages'), "\n")
    let s:errors += ['goda#log():'] + goda#log()
    let s:errors += ['rtp: ' . &runtimepath]
    let s:errors += ['files: '] + glob(s:base . '/*/.goda_pm/**', v:true, v:true)
  endif
  call writefile(empty(s:errors) ? ['ok'] : s:errors, $GODA_PM_RESULT)
  qall!
endfunction

autocmd test VimEnter * ++once ++nested call s:main()
