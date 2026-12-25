package main

import (
	"os"
	"strings"
	"testing"
)

func TestLoadConfig(t *testing.T) {
	const (
		head    = `{"hostname":"h","stateDir":"/tmp/s",`
		proxy   = `"proxy":"127.0.0.1:2",`
		forward = `"forwards":[{"name":"a","listen":"127.0.0.1:1","upstream":"https://a.example"}]`
	)
	serves := func(rows string) string { return head + proxy + forward + `,"serves":[` + rows + `]}` }
	for name, c := range map[string]struct{ body, want string }{
		"valid":                 {serves(`{"name":"ssh","port":22,"target":"127.0.0.1:22"}`), ""},
		"non-loopback listener": {head + proxy + `"forwards":[{"name":"a","listen":"0.0.0.0:1","upstream":"https://a.example"}]}`, "forward a: 0.0.0.0:1 is not a loopback"},
		"non-loopback proxy":    {head + `"proxy":"0.0.0.0:2",` + forward + `}`, "proxy: 0.0.0.0:2 is not a loopback"},
		"no proxy":              {head + forward + `}`, "proxy: missing port"},
		"non-loopback target":   {serves(`{"name":"ssh","port":22,"target":"10.0.0.1:22"}`), "serve ssh: 10.0.0.1:22 is not a loopback"},
		"unset port":            {serves(`{"name":"ssh","target":"127.0.0.1:22"}`), "port 0 is unset or taken"},
		"shared port":           {serves(`{"name":"ssh","port":22,"target":"127.0.0.1:22"},{"name":"b","port":22,"target":"127.0.0.1:23"}`), "port 22 is unset or taken"},
	} {
		path := t.TempDir() + "/config.json"
		if err := os.WriteFile(path, []byte(c.body), 0o600); err != nil {
			t.Fatal(err)
		}
		_, err := loadConfig(path)
		if (err == nil) != (c.want == "") || err != nil && !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s: error %v, want %q", name, err, c.want)
		}
	}
}
