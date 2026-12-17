package pm

import (
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"go.ymotongpoo.com/pbt"
)

const (
	pbtRuntime = "/runtime"
	pbtRtpDir  = "/state/.goda_pm"
	// pbtMaxPlugins is the most plugins of a case.
	pbtMaxPlugins = 8
)

// pbtPlugin is a plugin of a case, before it is made a Plugin.
type pbtPlugin struct {
	name     string
	rtp      string
	after    bool
	lazy     bool
	merged   bool
	priority int
	depends  []string
}

// layoutCase is the input of layoutRuntimepath: the runtimepath of the
// user with the runtime of Vim once, and the plugins.
type layoutCase struct {
	rtps    []string
	plugins []pbtPlugin
}

// pbtRtpDirs makes the directories of the plugins under the temporary
// directory: base/a/pN has an after directory, base/n/pN has none.
func pbtRtpDirs(t *testing.T) string {
	base := t.TempDir()
	for i := range pbtMaxPlugins {
		for _, dir := range []string{
			filepath.Join(base, "a", fmt.Sprintf("p%d", i), "after"),
			filepath.Join(base, "n", fmt.Sprintf("p%d", i)),
		} {
			if err := os.MkdirAll(dir, 0o755); err != nil {
				t.Fatal(err)
			}
		}
	}
	return base
}

// userRtps are the directories of the user, without the runtime of Vim,
// some of them repeated.
func userRtps() pbt.Gen[[]string] {
	return pbt.SliceOfN(pbt.SampledFrom([]string{
		"/u", "/u/after", "/v", "/v/after", "/site", "/site/after",
	}), 0, 5)
}

// genLayoutCase draws the plugins p0, p1... with their rtp under base (or
// none), depending on each other and on the plugins none0 and none1 that
// are not available, and the runtimepath with the runtime somewhere.
func genLayoutCase(base string) pbt.Gen[layoutCase] {
	return pbt.Custom("layoutCase", func(t *pbt.T) layoutCase {
		var c layoutCase
		user := userRtps().Draw(t, "user")
		at := pbt.IntRange(0, len(user)).Draw(t, "runtime at")
		c.rtps = slices.Insert(slices.Clone(user), at, pbtRuntime)

		n := pbt.IntRange(0, pbtMaxPlugins).Draw(t, "plugins")
		names := []string{"none0", "none1"}
		for i := range n {
			names = append(names, fmt.Sprintf("p%d", i))
		}
		for i := range n {
			p := pbtPlugin{name: fmt.Sprintf("p%d", i)}
			hasRtp := pbt.Frequency(pbt.W(9, pbt.Just(true)), pbt.W(1, pbt.Just(false))).Draw(t, p.name+" has rtp")
			p.after = pbt.Bool().Draw(t, p.name+" after")
			if hasRtp {
				dir := "n"
				if p.after {
					dir = "a"
				}
				p.rtp = filepath.Join(base, dir, p.name)
			} else {
				p.after = false
			}
			p.lazy = pbt.Bool().Draw(t, p.name+" lazy")
			p.merged = pbt.Frequency(pbt.W(3, pbt.Just(false)), pbt.W(1, pbt.Just(true))).Draw(t, p.name+" merged")
			p.priority = pbt.IntRange(-2, 2).Draw(t, p.name+" priority")
			p.depends = pbt.SliceOfN(pbt.SampledFrom(names), 0, 3).Draw(t, p.name+" depends")
			c.plugins = append(c.plugins, p)
		}
		return c
	})
}

// available makes the Plugins of the case.
func (c layoutCase) available() *availablePlugins {
	var ps []Plugin
	for _, p := range c.plugins {
		depends := []any{}
		for _, d := range p.depends {
			depends = append(depends, d)
		}
		ps = append(ps, Plugin{
			"name": p.name, "rtp": p.rtp, "lazy": p.lazy, "merged": p.merged,
			"priority": p.priority, "depends": depends,
		})
	}
	return available(ps...)
}

// loaded are the plugins loaded at startup with their rtp: not lazy.
func (c layoutCase) loaded() []pbtPlugin {
	var ps []pbtPlugin
	for _, p := range c.plugins {
		if p.rtp != "" && !p.lazy {
			ps = append(ps, p)
		}
	}
	return ps
}

// dependedOn are the names of the available dependencies of the plugins
// loaded at startup.
func (c layoutCase) dependedOn() map[string]bool {
	names := map[string]bool{}
	for _, p := range c.plugins {
		names[p.name] = false
	}
	deps := map[string]bool{}
	for _, p := range c.loaded() {
		for _, d := range p.depends {
			if _, ok := names[d]; ok {
				deps[d] = true
			}
		}
	}
	return deps
}

func countOf(s []string, v string) int {
	n := 0
	for _, e := range s {
		if e == v {
			n++
		}
	}
	return n
}

func layout(t *pbt.T, c layoutCase) runtimeLayout {
	l, err := layoutRuntimepath(c.rtps, pbtRuntime, pbtRtpDir, c.available())
	if err != nil {
		t.Fatalf("layoutRuntimepath: %v", err)
	}
	return l
}

// rtpDir is just before the runtime, and rtpDir/after is after the after
// directories of the plugins, just before the directories of the user
// after the runtime (~/.vim/after).
func TestPBTLayoutRtpDir(t *testing.T) {
	base := pbtRtpDirs(t)
	pbt.Check(t, func(t *pbt.T) {
		c := genLayoutCase(base).Draw(t, "case")
		l := layout(t, c)
		ri := slices.Index(l.rtps, pbtRuntime)
		if ri < 1 || l.rtps[ri-1] != pbtRtpDir {
			t.Fatalf("%q is not just before the runtime: %q", pbtRtpDir, l.rtps)
		}
		ai := slices.Index(l.rtps, pbtRtpDir+"/after")
		if ai < ri {
			t.Fatalf("%q is not after the runtime: %q", pbtRtpDir+"/after", l.rtps)
		}
		for _, e := range l.rtps[ri+1 : ai] {
			if !strings.HasPrefix(e, base) {
				t.Fatalf("%q is between the runtime and %q: %q", e, pbtRtpDir+"/after", l.rtps)
			}
		}
		user := c.rtps[slices.Index(c.rtps, pbtRuntime)+1:]
		if rest := l.rtps[ai+1:]; !slices.Equal(rest, user) {
			t.Fatalf("after %q: got %q, want those of the user %q", pbtRtpDir+"/after", rest, user)
		}
		if countOf(l.rtps, pbtRuntime) != 1 {
			t.Fatalf("the runtime is not once: %q", l.rtps)
		}
	}, pbt.Checks(2000))
}

// The directories of the user are all left, in their order.
func TestPBTLayoutKeepsRtps(t *testing.T) {
	base := pbtRtpDirs(t)
	pbt.Check(t, func(t *pbt.T) {
		c := genLayoutCase(base).Draw(t, "case")
		l := layout(t, c)
		// The plugins are not in the directories of the user, so that the
		// first match is the one.
		i := 0
		for _, e := range l.rtps {
			if i < len(c.rtps) && e == c.rtps[i] {
				i++
			}
		}
		if i < len(c.rtps) {
			t.Fatalf("%q of %q is not left in order: %q", c.rtps[i], c.rtps, l.rtps)
		}
	}, pbt.Checks(2000))
}

// The rtp of a plugin loaded at startup (not lazy, not merged) is once
// before the runtime, and its after directory once after it. The rtp of a
// merged plugin is not there, nor that of a lazy one that no plugin loaded
// at startup depends on.
func TestPBTLayoutPlugins(t *testing.T) {
	base := pbtRtpDirs(t)
	pbt.Check(t, func(t *pbt.T) {
		c := genLayoutCase(base).Draw(t, "case")
		l := layout(t, c)
		ri := slices.Index(l.rtps, pbtRuntime)
		deps := c.dependedOn()
		for _, p := range c.plugins {
			if p.rtp == "" {
				continue
			}
			after := p.rtp + "/after"
			switch {
			case p.merged:
				if slices.Contains(l.rtps, p.rtp) || slices.Contains(l.rtps, after) {
					t.Fatalf("merged %s is in %q", p.name, l.rtps)
				}
			case !p.lazy:
				if n := countOf(l.rtps, p.rtp); n != 1 {
					t.Fatalf("%s is %d times in %q", p.name, n, l.rtps)
				}
				if slices.Index(l.rtps, p.rtp) > ri {
					t.Fatalf("%s is after the runtime: %q", p.name, l.rtps)
				}
				want := 0
				if p.after {
					want = 1
				}
				if n := countOf(l.rtps, after); n != want {
					t.Fatalf("the after directory of %s is %d times in %q", p.name, n, l.rtps)
				}
				if p.after && slices.Index(l.rtps, after) < ri {
					t.Fatalf("the after directory of %s is before the runtime: %q", p.name, l.rtps)
				}
			case !deps[p.name]:
				if slices.Contains(l.rtps, p.rtp) {
					t.Fatalf("lazy %s is in %q", p.name, l.rtps)
				}
			}
		}
	}, pbt.Checks(2000))
}

// Of the plugins loaded at startup, the one of higher priority is nearer to
// the runtime (TestLayoutRuntimepath: "/low", "/high", rtpDir, runtime).
// The dependencies are left out: they come before them all.
func TestPBTLayoutPriority(t *testing.T) {
	base := pbtRtpDirs(t)
	pbt.Check(t, func(t *pbt.T) {
		c := genLayoutCase(base).Draw(t, "case")
		l := layout(t, c)
		deps := c.dependedOn()
		var ps []pbtPlugin
		for _, p := range c.loaded() {
			if !p.merged && !deps[p.name] {
				ps = append(ps, p)
			}
		}
		for _, a := range ps {
			for _, b := range ps {
				if a.priority > b.priority && slices.Index(l.rtps, a.rtp) < slices.Index(l.rtps, b.rtp) {
					t.Fatalf("%s (priority %d) is before %s (priority %d): %q",
						a.name, a.priority, b.name, b.priority, l.rtps)
				}
			}
		}
	}, pbt.Checks(2000))
}

// The dependencies not available of the plugins loaded at startup are the
// errors.
func TestPBTLayoutMissingDepends(t *testing.T) {
	base := pbtRtpDirs(t)
	pbt.Check(t, func(t *pbt.T) {
		c := genLayoutCase(base).Draw(t, "case")
		l := layout(t, c)
		var want []string
		for _, p := range c.loaded() {
			for _, d := range p.depends {
				if d == "none0" || d == "none1" {
					want = append(want, fmt.Sprintf("Not available dependency: %q in %s", d, p.name))
				}
			}
		}
		got := slices.Clone(l.errors)
		slices.Sort(got)
		slices.Sort(want)
		if !slices.Equal(got, want) {
			t.Fatalf("errors:\n got %q\nwant %q", got, want)
		}
	}, pbt.Checks(2000))
}

// Without the runtime of Vim in the runtimepath, it is an error.
func TestPBTLayoutNoRuntime(t *testing.T) {
	base := pbtRtpDirs(t)
	pbt.Check(t, func(t *pbt.T) {
		c := genLayoutCase(base).Draw(t, "case")
		rtps := slices.DeleteFunc(slices.Clone(c.rtps), func(s string) bool { return s == pbtRuntime })
		if _, err := layoutRuntimepath(rtps, pbtRuntime, pbtRtpDir, c.available()); err == nil {
			t.Fatalf("no error without the runtime: %q", rtps)
		}
	}, pbt.Checks(2000))
}
