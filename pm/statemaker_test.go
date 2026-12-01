package pm

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/Shougo/goda.vim/sdk"
)

// editorHost is the editor of the steps of makeState: it expands the
// paths with the environment, evaluates the expressions of evals, says
// has() of the features of has, and keeps the errors printed.
type editorHost struct {
	nvim   bool
	evals  map[string]any
	has    map[string]bool
	errors []string
}

func (h *editorHost) Meta() sdk.Meta {
	if h.nvim {
		return sdk.Meta{Host: sdk.HostNvim}
	}
	return sdk.Meta{Host: sdk.HostVim}
}

func (h *editorHost) Call(_ context.Context, fn string, args ...any) (any, error) {
	switch fn {
	case "goda_pm#util#_expand":
		return os.ExpandEnv(args[0].(string)), nil
	case "eval":
		return h.evals[args[0].(string)], nil
	case "has":
		if h.has[args[0].(string)] {
			return int64(1), nil
		}
		return int64(0), nil
	}
	return nil, nil
}

func (h *editorHost) Notify(_ context.Context, fn string, args ...any) error {
	if fn == "goda_pm#util#_error" {
		h.errors = append(h.errors, args[0].(string))
	}
	return nil
}

func (h *editorHost) Eval(context.Context, string) (any, error) { return nil, nil }
func (h *editorHost) Cmd(context.Context, string) error         { return nil }

// newTestStateMaker is a stateMaker of the configuration ret, with no
// protocols, in a temporary base directory.
func newTestStateMaker(t *testing.T, h *editorHost, ret *ConfigReturn) *stateMaker {
	t.Helper()
	m := &stateMaker{s: &Server{}, ctx: context.Background(), h: h,
		basePath: t.TempDir(), name: "test", options: DefaultOptions(), ret: ret}
	m.ps = m.s.protocols(h, m.basePath, &m.options)
	return m
}

func names(ps []Plugin) []string {
	var out []string
	for _, p := range ps {
		out = append(out, p.Name())
	}
	return out
}

func TestLoadPluginsGroups(t *testing.T) {
	dir := t.TempDir()
	h := &editorHost{}
	m := newTestStateMaker(t, h, &ConfigReturn{
		Groups: map[string]Plugin{
			"lazy": {"lazy": true, "on_cmd": "FromGroup"},
			"ft":   {"on_ft": "go"},
		},
		Plugins: []Plugin{
			// Its own values over those of its groups.
			{"name": "a", "path": dir, "group": []any{"lazy", "ft"}, "on_cmd": "Own"},
			{"name": "b", "path": dir, "group": "none"},
		},
	})
	record, _ := m.loadPlugins()
	a := record["a"]
	if !a.Bool("lazy") || a.String("on_cmd") != "Own" || a.String("on_ft") != "go" {
		t.Errorf("a: %v", a)
	}
	if want := []string{`Not available group: "none" in b`}; !slices.Equal(h.errors, want) {
		t.Errorf("errors %q, want %q", h.errors, want)
	}
}

func TestLoadPluginsDuplicated(t *testing.T) {
	dir := t.TempDir()
	h := &editorHost{}
	m := newTestStateMaker(t, h, &ConfigReturn{Plugins: []Plugin{
		{"name": "a", "path": dir},
		{"name": "b", "path": dir},
		{"name": "a", "path": dir},
	}})
	record, available := m.loadPlugins()
	if len(record) != 2 {
		t.Errorf("record %v", record)
	}
	// The last of the duplicated ones is loaded, after the others.
	if got := names(available.list); !slices.Equal(got, []string{"b", "a"}) {
		t.Errorf("available %q", got)
	}
	if want := []string{`Duplicated plugin is detected: "a"`}; !slices.Equal(h.errors, want) {
		t.Errorf("errors %q, want %q", h.errors, want)
	}
}

func TestLoadPluginsIf(t *testing.T) {
	dir := t.TempDir()
	h := &editorHost{evals: map[string]any{"has('nvim')": int64(1), "0": int64(0)}}
	m := newTestStateMaker(t, h, &ConfigReturn{Plugins: []Plugin{
		{"name": "expr", "path": dir, "if": "has('nvim')"},
		{"name": "exprfalse", "path": dir, "if": "0"},
		{"name": "value", "path": dir, "if": false},
		{"name": "missing", "path": filepath.Join(dir, "missing")},
		{"name": "nopath"},
	}})
	_, available := m.loadPlugins()
	if got := names(available.list); !slices.Equal(got, []string{"expr"}) {
		t.Errorf("available %q", got)
	}
	if want := []string{`"path" must be set: "nopath"`}; !slices.Equal(h.errors, want) {
		t.Errorf("errors %q, want %q", h.errors, want)
	}
}

func TestReadMultipleHook(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("GODA_PM_TEST_DIR", dir)
	file := filepath.Join(dir, "hooks.vim")
	if err := os.WriteFile(file, []byte("\" hook_add {{{\nlet g:add = 1\n\" }}}\n"+
		"\" hook_source {{{\nlet g:source = 1\n\" }}}\n"+
		"\" hook_post_source {{{\nlet g:post = 1\n\" }}}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	h := &editorHost{}
	m := newTestStateMaker(t, h, &ConfigReturn{})
	mh := MultipleHook{Plugins: []string{"a", "b"}, HookAdd: "let g:kept = 1",
		HooksFile: "$GODA_PM_TEST_DIR/hooks.vim"}
	got := m.readMultipleHook(mh)
	want := MultipleHook{Plugins: []string{"a", "b"}, HooksFile: mh.HooksFile,
		HookAdd: "let g:add = 1", HookSource: "let g:source = 1", HookPostSource: "let g:post = 1"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v, want %+v", got, want)
	}

	// Without the file: as it is, and the error printed.
	mh.HooksFile = "$GODA_PM_TEST_DIR/none.vim"
	if got := m.readMultipleHook(mh); !reflect.DeepEqual(got, mh) {
		t.Errorf("no file: %+v", got)
	}
	if len(h.errors) != 1 || !strings.HasPrefix(h.errors[0], "hooks file: ") {
		t.Errorf("errors %q", h.errors)
	}
}

func TestInitPluginLuaHooks(t *testing.T) {
	p := Plugin{"name": "a", "path": "a", "hook_add": "let g:a = 1",
		"lua_add": "vim.g.b = 1", "lua_source": "vim.g.c = 1"}
	got := InitPlugin(p.Clone(), "/base", true)
	if want := "let g:a = 1\nlua <<EOF\nvim.g.b = 1\nEOF\n"; got.String("hook_add") != want {
		t.Errorf("hook_add %q, want %q", got.String("hook_add"), want)
	}
	if want := "lua <<EOF\nvim.g.c = 1\nEOF\n"; got.String("hook_source") != want {
		t.Errorf("hook_source %q, want %q", got.String("hook_source"), want)
	}
	// Without Lua: the lua_ hooks are not hooks.
	got = InitPlugin(p.Clone(), "/base", false)
	if got.String("hook_add") != "let g:a = 1" || got.Has("hook_source") {
		t.Errorf("without Lua: %v", got)
	}
}

func TestConfigArgsEditor(t *testing.T) {
	ctx := context.Background()
	t.Setenv("GODA_PM_TEST_DIR", "/test")
	for _, nvim := range []bool{false, true} {
		h := &editorHost{nvim: nvim, has: map[string]bool{"win32": true}}
		c := &ConfigArgs{Host: h}
		if c.IsNvim() != nvim {
			t.Errorf("IsNvim %v", c.IsNvim())
		}
		for feature, want := range map[string]bool{"win32": true, "mac": false} {
			if got, err := c.Has(ctx, feature); err != nil || got != want {
				t.Errorf("Has(%q) %v %v", feature, got, err)
			}
		}
		if got, err := c.Expand(ctx, "$GODA_PM_TEST_DIR/a"); err != nil || got != "/test/a" {
			t.Errorf("Expand %q %v", got, err)
		}
	}
}

// Values as Vim and the configurations give them.
func TestTruthyAndInt(t *testing.T) {
	for _, tc := range []struct {
		v      any
		truthy bool
		n      int
	}{
		{nil, false, 0},
		{true, true, 1},
		{false, false, 0},
		{2, true, 2},
		{int64(0), false, 0},
		{1.5, true, 1},
		{0.0, false, 0},
		{json.Number("3"), true, 3},
		{json.Number("0"), false, 0},
		{"1", true, 0},
		{"0", false, 0},
		{"abc", false, 0},
		{[]any{}, true, 0},
	} {
		if got := Truthy(tc.v); got != tc.truthy {
			t.Errorf("Truthy(%#v) = %v", tc.v, got)
		}
		if got := (Plugin{"k": tc.v}).Int("k"); got != tc.n {
			t.Errorf("Int(%#v) = %d", tc.v, got)
		}
	}
}
