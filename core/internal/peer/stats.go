// SPDX-License-Identifier: GPL-3.0-or-later

package peer

import "sort"

// PeerInfo is a read-only snapshot of one remote peer, used by the control
// protocol and the macOS devices page.
type PeerInfo struct {
	Address           string `json:"address"`
	State             string `json:"state"`
	Connected         bool   `json:"connected"`
	RTTMillis         int32  `json:"rtt_ms"`
	Endpoint          string `json:"endpoint"`
	LastActiveSeconds int64  `json:"last_active_seconds"`
}

// Stats reports how many peers are known and how many completed the heartbeat
// handshake. The macOS daemon surfaces these counters in the UI.
func (m *Manager) Stats() (peers int32, connected int32) {
	for _, p := range m.snapshotPeers() {
		peers++
		if _, ok := p.IsConnected(); ok {
			connected++
		}
	}
	return peers, connected
}

// Peers returns a snapshot of the peer table sorted by tunnel address.
func (m *Manager) Peers() []PeerInfo {
	peers := m.snapshotPeers()
	infos := make([]PeerInfo, 0, len(peers))
	for _, p := range peers {
		infos = append(infos, p.Snapshot())
	}
	sort.Slice(infos, func(i, j int) bool { return infos[i].Address < infos[j].Address })
	return infos
}
