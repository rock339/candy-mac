// SPDX-License-Identifier: GPL-3.0-or-later

//go:build darwin

package tun

import "testing"

func TestNormalizeRouteDestination(t *testing.T) {
	cases := []struct {
		dest    string
		network string
		prefix  int
		ok      bool
	}{
		{"192.168.202", "192.168.202.0", 24, true},
		{"192.168.202/30", "192.168.202.0", 30, true},
		{"10", "10.0.0.0", 8, true},
		{"172.16", "172.16.0.0", 16, true},
		{"192.168.204.7", "192.168.204.7", 32, true},
		{"192.168.204.7/32", "192.168.204.7", 32, true},
		{"default", "", 0, false},
		{"link#25", "", 0, false},
		{"not-an-ip", "", 0, false},
	}
	for _, item := range cases {
		network, prefix, ok := normalizeRouteDestination(item.dest)
		if ok != item.ok || network != item.network || prefix != item.prefix {
			t.Errorf("%s => (%q, %d, %v), want (%q, %d, %v)",
				item.dest, network, prefix, ok, item.network, item.prefix, item.ok)
		}
	}
}

func TestParseRouteTable(t *testing.T) {
	table := `Destination        Gateway            Flags        Netif Expire
default            192.168.1.1        UGScg          en0
127                127.0.0.1          UCS            lo0
192.168.202        link#25            UCS            utun5
192.168.202.73     link#25            UH             utun5
192.168.203        link#26            UCS            en0
192.168.204.7      link#25            UH             utun5
224.0.0.251        1:0:5e:0:0:fb      UHmLWI         en0
`
	owners := parseRouteTable(table)
	cases := map[string]string{
		"192.168.202.0/24": "utun5",
		"192.168.202.73/32": "utun5",
		"192.168.203.0/24": "en0",
		"192.168.204.7/32": "utun5",
		"224.0.0.251/32":   "en0",
	}
	for key, want := range cases {
		if got := owners[key]; got != want {
			t.Errorf("%s owner = %q, want %q", key, got, want)
		}
	}
	if _, ok := owners["0.0.0.0/0"]; ok {
		t.Error("default route must not be treated as a subnet conflict")
	}
}
