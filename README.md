# goda-pm.vim

A plugin manager for Vim and Neovim on
[goda.vim](https://github.com/Shougo/goda.vim): the successor of
[dpp.vim](https://github.com/Shougo/dpp.vim), with the configuration in Go
instead of TypeScript, and no Deno.

- The startup does not use the binary: as dpp.vim, goda-pm writes a state
  (a startup script and the plugins) once, and `goda_pm#min#load_state()`
  sources it.
- The protocols and the exts are in repositories of their own:
  [goda-pm-ext](https://github.com/Shougo/goda-pm-ext) (Go packages): the
  protocols `git` and `http` (dpp-protocol-git, dpp-protocol-http; http
  needs no curl, unzip nor tar), the ext `installer` (dpp-ext-installer),
  the TOML files of dpp-ext-toml (they work as they are), the local plugins
  (dpp-ext-local) and the source `goda_pm` of
  [goda-fi.vim](https://github.com/Shougo/goda-fi.vim) (ddu-source-dpp);
  [goda-pm-ext-lazy.vim](https://github.com/Shougo/goda-pm-ext-lazy.vim):
  the lazy loading (dpp-ext-lazy).
- A Lua entry: `require('goda_pm')`.
- The binaries of the goda.vim plugins are built with the plugins installed
  (`g:goda#workspace` of goda.vim), with no `go get -u`: after an update, they
  are built again when they start (goda.vim 0.14.2 or later), or by the
  installer at once for the plugins loaded (goda.vim 0.20.0 or later, and
  goda-pm-ext 0.2.1 or later): no `hook_post_update` is needed for them.
  With goda.vim 0.22.0 or later, go builds them in the background.

Before 1.0.0, a change that breaks extensions or configurations is made only
in a minor version and said in its release.

## Requirements

- Vim 9.1 or Neovim 0.11
- Go 1.26
- git
- [goda.vim](https://github.com/Shougo/goda.vim) 0.7 or later (to make the
  state and to install the plugins)

## Usage

The configuration is a Go module in `~/.vim/goda-pm` (Neovim:
`stdpath('config') .. '/goda-pm'`): it adds the protocols and the exts, and
gives the plugins (a whole one, which loads TOML files and the plugins of
`~/work`: [the author's](https://github.com/Shougo/shougo-s-github/tree/master/vim/rc/goda-pm)).

```go
import (
	"github.com/Shougo/goda-pm-ext-lazy.vim/ext/lazy"
	"github.com/Shougo/goda-pm-ext/ext/installer"
	"github.com/Shougo/goda-pm-ext/ext/protocol/git"
	"github.com/Shougo/goda-pm-ext/ext/toml"
	"github.com/Shougo/goda-pm.vim/pm"
)

func main() {
	b := pm.New()
	b.AddProtocol(git.New(git.Params{}))
	b.AddExt(installer.New(installer.Params{}))
	b.SetConfig(func(ctx context.Context, c *pm.ConfigArgs) (*pm.ConfigReturn, error) {
		t, err := toml.Load(ctx, c.Host, "$BASE_DIR/dpp.toml", nil)
		if err != nil {
			return nil, err
		}
		r, err := lazy.MakeState(ctx, c.Host, t.Plugins)
		if err != nil {
			return nil, err
		}
		return &pm.ConfigReturn{Plugins: r.Plugins, StateLines: r.StateLines}, nil
	})
	b.Main()
}
```

Clone goda-pm.vim, goda.vim and goda-pm-ext-lazy.vim where the protocol `git`
puts them (list them in your TOML files too, not lazy, and they are updated
as the others):

```sh
git clone https://github.com/Shougo/goda-pm.vim ~/.cache/goda-pm/repos/github.com/Shougo/goda-pm.vim
git clone https://github.com/Shougo/goda.vim ~/.cache/goda-pm/repos/github.com/Shougo/goda.vim
git clone https://github.com/Shougo/goda-pm-ext-lazy.vim ~/.cache/goda-pm/repos/github.com/Shougo/goda-pm-ext-lazy.vim
```

In your vimrc:

```vim
" goda-pm.vim must be in 'runtimepath'.
set runtimepath^=~/.cache/goda-pm/repos/github.com/Shougo/goda-pm.vim

const s:base = '~/.cache/goda-pm'
let $BASE_DIR = '<script>:h'->expand()

if s:base->goda_pm#min#load_state()
  " No state: goda.vim and goda-pm-ext-lazy.vim are needed to make it.
  set runtimepath^=~/.cache/goda-pm/repos/github.com/Shougo/goda.vim
  set runtimepath^=~/.cache/goda-pm/repos/github.com/Shougo/goda-pm-ext-lazy.vim
  autocmd VimEnter * ++once call goda_pm#make_state(s:base)
endif

filetype plugin indent on
syntax on
```

`goda_pm#make_state()` builds the configuration when it is newer than the
binary, and makes the state in the background. Restart Vim, and install the
plugins:

```vim
call goda_pm#async_ext_action('installer', 'install')
```

See `:help goda-pm` for everything else, and `:help goda-pm-dpp` for the
differences from dpp.vim.
