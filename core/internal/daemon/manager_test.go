// SPDX-License-Identifier: GPL-3.0-or-later

package daemon

import "testing"

func TestLogRingKeepsNewestEntries(t *testing.T) {
	ring := newLogRing()
	for i := 0; i < logRingSize+20; i++ {
		ring.Append("info", "line")
	}
	entries := ring.Recent(logRingSize)
	if len(entries) != logRingSize {
		t.Fatalf("expected %d entries, got %d", logRingSize, len(entries))
	}
	if entries[len(entries)-1].Line != "line" {
		t.Fatalf("unexpected last entry: %+v", entries[len(entries)-1])
	}
}

func TestLogRingRecentLimit(t *testing.T) {
	ring := newLogRing()
	for i := 0; i < 10; i++ {
		ring.Append("info", "x")
	}
	if got := len(ring.Recent(3)); got != 3 {
		t.Fatalf("expected 3 entries, got %d", got)
	}
	if got := len(ring.Recent(0)); got != 10 {
		t.Fatalf("zero limit should keep default window, got %d", got)
	}
	if got := len(newLogRing().Recent(5)); got != 0 {
		t.Fatalf("empty ring should return nothing, got %d", got)
	}
}

func TestRouteSignature(t *testing.T) {
	first := []RouteInfo{
		{Dst: "192.168.203.0", Prefix: 24, Next: "192.168.202.1"},
		{Dst: "192.168.204.0", Prefix: 24, Next: "192.168.202.1"},
	}
	if routeSignature(first) != routeSignature(first) {
		t.Fatal("signature must be stable")
	}
	second := append([]RouteInfo(nil), first...)
	second[1].Prefix = 25
	if routeSignature(first) == routeSignature(second) {
		t.Fatal("signature must change when a prefix changes")
	}
}

func TestPhysicalInterfaceFilter(t *testing.T) {	physical := []string{"en0", "en5", "eno1"}
	virtual := []string{
		"utun4", "lo0", "gif0", "stf0", "awdl0", "llw0",
		"anpi0", "bridge0", "ap1", "ppp0", "ipsec0",
		"tun0", "tap0", "vmnet1", "vmenet0",
	}
	for _, name := range physical {
		if !isPhysicalInterface(name) {
			t.Errorf("%s should be treated as physical", name)
		}
	}
	for _, name := range virtual {
		if isPhysicalInterface(name) {
			t.Errorf("%s should be filtered out", name)
		}
	}
}

func TestAllowedCredAllowsAdminGroup(t *testing.T) {
	if !allowedCred(peerCred{uid: 0}) {
		t.Fatal("root must be allowed")
	}
	if !allowedCred(peerCred{uid: 501, gid: adminGID}) {
		t.Fatal("admin primary group must be allowed")
	}
	if !allowedCred(peerCred{uid: 501, gid: 20, groups: []uint32{20, adminGID}}) {
		t.Fatal("admin supplementary group must be allowed")
	}
}
