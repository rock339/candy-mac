// SPDX-License-Identifier: GPL-3.0-or-later

package client

import (
	"github.com/rock339/candy-go/internal/core"
	"github.com/rock339/candy-go/internal/peer"
)

// Stats reports peer counts and whether a relay data connection is active.
func (c *Client) Stats() (peers, connected int32, relay bool) {
	peers, connected = c.peer.Stats()
	relay = c.ws.RelayActive()
	return peers, connected, relay
}

// Peers returns the current peer table for the devices page.
func (c *Client) Peers() []peer.PeerInfo { return c.peer.Peers() }

// Traffic returns cumulative tunnel bytes: rx leaves the host, tx arrives.
func (c *Client) Traffic() (rx, tx uint64) { return c.tun.Traffic() }

// Routes returns the routes pushed by the server.
func (c *Client) Routes() []core.SysRouteEntry { return c.tun.Routes() }

// InterfaceName returns the kernel tunnel interface name, if assigned.
func (c *Client) InterfaceName() string { return c.tun.InterfaceName() }
