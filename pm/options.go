package pm

import (
	"bytes"
	"encoding/json"
	"fmt"
)

// Params are the params of an ext or a protocol, as the configuration gives
// them. Each decodes them into its own type with DecodeParams.
type Params = map[string]any

// Options are dpp.vim's options: the configuration sets them (ConfigArgs.
// Options), and they are kept in the state for the ext actions.
type Options struct {
	// ExtParams are the params of the exts, by ext name.
	ExtParams map[string]Params `json:"extParams"`
	// HooksFileMarker is the start and the end of a hook in a hooks file.
	HooksFileMarker string `json:"hooksFileMarker"`
	// InlineVimrcs are Vim script (or Lua) files put in the startup script.
	InlineVimrcs []string `json:"inlineVimrcs"`
	// ProtocolParams are the params of the protocols, by protocol name.
	ProtocolParams map[string]Params `json:"protocolParams"`
	// Protocols are the protocols that detect a plugin, in order: all the
	// protocols added, in the order they were, when empty.
	Protocols []string `json:"protocols"`
	// SkipMergeFilenamePattern: the files (a Go regexp) that are not
	// merged.
	SkipMergeFilenamePattern string `json:"skipMergeFilenamePattern"`
}

// DefaultOptions are the options before the configuration changes them.
func DefaultOptions() Options {
	return Options{
		ExtParams:                map[string]Params{},
		HooksFileMarker:          "{{{,}}}",
		InlineVimrcs:             []string{},
		ProtocolParams:           map[string]Params{},
		Protocols:                []string{},
		SkipMergeFilenamePattern: `^tags(?:-\w\w)?$|^package\.json$|\.md$`,
	}
}

// DecodeParams decodes params over dst, a pointer to the params of an ext or
// a protocol that holds their defaults: the params given replace them, the
// others stay. A param that is not in dst is an error, as in goda-cmp and
// goda-fi: a name mistyped is not ignored.
func DecodeParams(params Params, dst any) error {
	if len(params) == 0 {
		return nil
	}
	b, err := json.Marshal(params)
	if err != nil {
		return err
	}
	dec := json.NewDecoder(bytes.NewReader(b))
	dec.DisallowUnknownFields()
	if err := dec.Decode(dst); err != nil {
		return fmt.Errorf("params: %w", err)
	}
	return nil
}

// DecodeAttrs decodes the attributes of a plugin for an ext or a protocol
// (its extAttrs, its protocolAttrs) over dst. The attributes of the other
// exts are there too: unknown attributes are ignored.
func DecodeAttrs(attrs map[string]any, dst any) error {
	if len(attrs) == 0 {
		return nil
	}
	b, err := json.Marshal(attrs)
	if err != nil {
		return err
	}
	if err := json.Unmarshal(b, dst); err != nil {
		return fmt.Errorf("attrs: %w", err)
	}
	return nil
}
