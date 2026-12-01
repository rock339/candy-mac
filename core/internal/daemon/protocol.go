// SPDX-License-Identifier: GPL-3.0-or-later

package daemon

import "encoding/json"

// Request is one control command sent by the UI over the Unix socket.
type Request struct {
	ID     int64           `json:"id"`
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
}

// Response answers exactly one Request, matched by ID.
type Response struct {
	ID     int64  `json:"id"`
	OK     bool   `json:"ok"`
	Error  string `json:"error,omitempty"`
	Result any    `json:"result,omitempty"`
}

// Event is an asynchronous notification pushed to subscribed clients.
type Event struct {
	Event string `json:"event"`
	Data  any    `json:"data"`
}

// Profile is the subset of candy-go configuration the app can edit.
type Profile struct {
	Name        string `json:"name"`
	WebSocket   string `json:"websocket"`
	Password    string `json:"password"`
	Tun         string `json:"tun"`
	Stun        string `json:"stun"`
	Localhost   string `json:"localhost"`
	Port        int    `json:"port"`
	Discovery   int    `json:"discovery"`
	RouteCost   int    `json:"route_cost"`
	Connections int    `json:"connections"`
	MTU         int    `json:"mtu"`
	Insecure    bool   `json:"insecure"`
	CAPEM       string `json:"ca_pem"`
	Debug       bool   `json:"debug"`
}

// RouteInfo is one system route pushed by the server.
type RouteInfo struct {
	Dst    string `json:"dst"`
	Prefix int    `json:"prefix"`
	Next   string `json:"next"`
}

// Status is the full runtime snapshot shown by the app.
type Status struct {
	State         string      `json:"state"`
	Detail        string      `json:"detail"`
	Version       string      `json:"version"`
	PID           int         `json:"pid"`
	UptimeSeconds int64       `json:"uptime_seconds"`
	ProfileName   string      `json:"profile_name"`
	TunnelCIDR    string      `json:"tunnel_cidr"`
	Interface     string      `json:"interface"`
	Peers         int32       `json:"peers"`
	Connected     int32       `json:"connected"`
	Relay         bool        `json:"relay"`
	RxBytes       uint64      `json:"rx_bytes"`
	TxBytes       uint64      `json:"tx_bytes"`
	Routes        []RouteInfo `json:"routes"`
}

// LogEntry is one line of daemon output kept in the in-memory ring.
type LogEntry struct {
	Time  string `json:"time"`
	Level string `json:"level"`
	Line  string `json:"line"`
}

// ConnectParams carries the profile used for a new session.
type ConnectParams struct {
	Profile Profile `json:"profile"`
}

// LogsSinceParams limits how many buffered lines are returned.
type LogsSinceParams struct {
	Limit int `json:"limit"`
}

// LogsResult is returned by logs.since.
type LogsResult struct {
	Entries []LogEntry `json:"entries"`
}

// PeerInfo is one remote peer reported by the client.
type PeerInfo struct {
	Address           string `json:"address"`
	State             string `json:"state"`
	Connected         bool   `json:"connected"`
	RTTMillis         int32  `json:"rtt_ms"`
	Endpoint          string `json:"endpoint"`
	LastActiveSeconds int64  `json:"last_active_seconds"`
}

// PeersResult is returned by the peers command.
type PeersResult struct {
	Entries []PeerInfo `json:"entries"`
}

// DiagnoseResult bundles everything needed to file a bug report.
type DiagnoseResult struct {
	Status     Status     `json:"status"`
	Profile    Profile    `json:"profile"`
	RecentLogs []LogEntry `json:"recent_logs"`
	StateDir   string     `json:"state_dir"`
	Socket     string     `json:"socket"`
}
