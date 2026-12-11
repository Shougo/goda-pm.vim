module github.com/Shougo/goda-pm.vim/e2e

go 1.26.0

require (
	github.com/Shougo/goda-pm-ext v0.2.0
	github.com/Shougo/goda-pm-ext-lazy.vim v0.2.0
	github.com/Shougo/goda-pm.vim v0.5.0
)

require (
	github.com/Shougo/goda.vim v0.18.0 // indirect
	github.com/pelletier/go-toml/v2 v2.4.3 // indirect
)

// This goda-pm.vim.
replace github.com/Shougo/goda-pm.vim => ../
