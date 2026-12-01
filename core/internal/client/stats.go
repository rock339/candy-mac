// SPDX-License-Identifier: GPL-3.0-or-later

package client

// Stats reports peer counts and whether a relay data connection is active.
func (c *Client) Stats() (peers, connected int32, relay bool) {
	peers, connected = c.peer.Stats()
	relay = c.ws.RelayActive()
	return peers, connected, relay
}
