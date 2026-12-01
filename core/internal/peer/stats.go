// SPDX-License-Identifier: GPL-3.0-or-later

package peer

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
