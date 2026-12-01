// SPDX-License-Identifier: GPL-3.0-or-later

package daemon

import (
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/rock339/candy-go/internal/client"
	"github.com/rock339/candy-go/internal/config"
	"github.com/rock339/candy-go/internal/core"
	"github.com/rock339/candy-go/internal/utils"
	"github.com/rock339/candy-go/internal/version"
)

// Client states reported to the UI.
const (
	StateIdle         = "idle"
	StateConnecting   = "connecting"
	StateOnline       = "online"
	StateReconnecting = "reconnecting"
	StateStopping     = "stopping"
)

// Manager owns the single candy client session and notifies subscribers about
// state, statistics, routes and logs.
type Manager struct {
	mu    sync.Mutex
	state string
	// detail carries the current endpoint or a human readable reason.
	detail string
	// profile is the configuration of the active or last session.
	profile Profile
	cur     *client.Client
	// stopped tells the supervisor loop to exit instead of reconnecting.
	stopped     bool
	sessionDone chan struct{}
	// generation invalidates the previous supervisor if a new session starts
	// before the old goroutine has fully unwound.
	generation int64

	startedAt time.Time
	stateDir  string
	logs      *LogRing
	broadcast func(Event)

	online    bool
	lastIface string
	routesSig string
	localIP   string
}

// NewManager creates a daemon manager. Attach a subscriber with SetBroadcast
// before accepting control connections.
func NewManager(stateDir string) *Manager {
	m := &Manager{
		state:     StateIdle,
		startedAt: time.Now(),
		stateDir:  stateDir,
		logs:      newLogRing(),
	}
	utils.SetLogSink(m.onLog)
	utils.SetLogTimestamp(true)
	go m.statsLoop()
	return m
}

// SetBroadcast installs the event sink used to push updates to the UI.
func (m *Manager) SetBroadcast(fn func(Event)) {
	m.mu.Lock()
	m.broadcast = fn
	m.mu.Unlock()
}

// emit forwards an event without holding the manager lock.
func (m *Manager) emit(event Event) {
	m.mu.Lock()
	fn := m.broadcast
	m.mu.Unlock()
	if fn != nil {
		fn(event)
	}
}

func (m *Manager) onLog(level, line string) {
	entry := m.logs.Append(level, line)
	m.emit(Event{Event: "log", Data: entry})
}

// Logs returns buffered log lines for logs.since.
func (m *Manager) Logs(limit int) []LogEntry { return m.logs.Recent(limit) }

// Connect starts a session with the supplied profile.
func (m *Manager) Connect(p Profile) error {
	p.WebSocket = strings.TrimSpace(p.WebSocket)
	if p.WebSocket == "" {
		return fmt.Errorf("服务器地址不能为空")
	}
	if !strings.HasPrefix(p.WebSocket, "ws://") && !strings.HasPrefix(p.WebSocket, "wss://") {
		return fmt.Errorf("服务器地址必须以 ws:// 或 wss:// 开头")
	}
	if p.MTU <= 0 {
		p.MTU = 1400
	}
	if p.MTU > 9000 {
		return fmt.Errorf("MTU 不能超过 9000")
	}
	if p.Connections < 1 {
		p.Connections = 1
	}
	if p.Connections > 8 {
		p.Connections = 8
	}
	p.Name = strings.TrimSpace(p.Name)
	p.Localhost = strings.TrimSpace(p.Localhost)
	p.Stun = strings.TrimSpace(p.Stun)
	if p.Localhost != "" {
		ip := net.ParseIP(p.Localhost)
		if ip == nil || ip.To4() == nil {
			return fmt.Errorf("本机 IPv4 地址无效: %s", p.Localhost)
		}
	}
	if p.Port < 0 || p.Port > 65535 {
		return fmt.Errorf("UDP 端口必须在 0 到 65535 之间")
	}

	m.mu.Lock()
	if m.state != StateIdle {
		m.mu.Unlock()
		return fmt.Errorf("客户端已在运行")
	}
	if p.Debug {
		utils.SetLogLevel(utils.LevelDebug)
	} else {
		utils.SetLogLevel(utils.LevelInfo)
	}
	m.profile = p
	m.stopped = false
	m.online = false
	m.lastIface = ""
	m.routesSig = ""
	m.localIP = ""
	m.state = StateConnecting
	m.detail = p.WebSocket
	m.generation++
	gen := m.generation
	m.sessionDone = make(chan struct{})
	m.mu.Unlock()

	utils.Infof("connecting to %s", p.WebSocket)
	m.emitState()
	go m.supervisor(gen)
	return nil
}

// Disconnect stops the active session and waits for its goroutines to exit.
func (m *Manager) Disconnect() {
	m.mu.Lock()
	if m.state == StateIdle || m.state == StateStopping {
		m.mu.Unlock()
		return
	}
	m.stopped = true
	done := m.sessionDone
	inst := m.cur
	gen := m.generation
	m.state = StateStopping
	m.detail = "正在断开"
	m.mu.Unlock()

	m.emitState()
	if inst != nil {
		inst.Shutdown()
	}
	if done != nil {
		select {
		case <-done:
		case <-time.After(5 * time.Second):
			utils.Warnf("disconnect timed out, forcing idle state")
		}
	}
	// A newer session owns the state if one was somehow started meanwhile.
	m.setStateGen(gen, StateIdle, "")
}

// Stop is used on shutdown: it disconnects without emitting a final idle event.
func (m *Manager) Stop() { m.Disconnect() }

// Status builds a snapshot from the active client, if any.
func (m *Manager) Status() Status {
	m.mu.Lock()
	st := Status{
		State:         m.state,
		Detail:        m.detail,
		Version:       version.Version,
		PID:           os.Getpid(),
		UptimeSeconds: int64(time.Since(m.startedAt).Seconds()),
		ProfileName:   m.profile.Name,
	}
	cur := m.cur
	m.mu.Unlock()

	st.Routes = []RouteInfo{}
	if cur == nil {
		return st
	}
	st.TunnelCIDR = cur.TunCIDR()
	st.Interface = cur.InterfaceName()
	st.Peers, st.Connected, st.Relay = cur.Stats()
	st.RxBytes, st.TxBytes = cur.Traffic()
	for _, route := range cur.Routes() {
		st.Routes = append(st.Routes, RouteInfo{
			Dst:    route.Dst.And(route.Mask).String(),
			Prefix: route.Mask.Prefix(),
			Next:   route.Nexthop.String(),
		})
	}
	return st
}

// Diagnose returns the status plus a masked profile and buffered logs.
func (m *Manager) Diagnose() DiagnoseResult {
	m.mu.Lock()
	profile := m.profile
	stateDir := m.stateDir
	m.mu.Unlock()
	if profile.Password != "" {
		profile.Password = "********"
	}
	return DiagnoseResult{
		Status:     m.Status(),
		Profile:    profile,
		RecentLogs: m.logs.Recent(200),
		StateDir:   stateDir,
	}
}

// Peers returns the peer table of the active session for the devices page.
func (m *Manager) Peers() PeersResult {
	m.mu.Lock()
	cur := m.cur
	m.mu.Unlock()

	result := PeersResult{Entries: []PeerInfo{}}
	if cur == nil {
		return result
	}
	for _, p := range cur.Peers() {
		result.Entries = append(result.Entries, PeerInfo{
			Address:           p.Address,
			State:             p.State,
			Connected:         p.Connected,
			RTTMillis:         p.RTTMillis,
			Endpoint:          p.Endpoint,
			LastActiveSeconds: p.LastActiveSeconds,
		})
	}
	return result
}

func (m *Manager) emitState() {
	m.emit(Event{Event: "state", Data: m.Status()})
}

// aliveGen reports whether the supervisor for gen still owns the session.
func (m *Manager) aliveGen(gen int64) bool {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.generation == gen && !m.stopped
}

// setStateGen only applies a state change if gen is still current, so a slow
// supervisor from a previous session cannot overwrite the new one.
func (m *Manager) setStateGen(gen int64, state, detail string) {
	m.mu.Lock()
	if m.generation != gen {
		m.mu.Unlock()
		return
	}
	if m.state == state && m.detail == detail {
		m.mu.Unlock()
		return
	}
	m.state = state
	m.detail = detail
	m.mu.Unlock()
	m.emitState()
}

func (m *Manager) supervisor(gen int64) {
	m.mu.Lock()
	done := m.sessionDone
	m.mu.Unlock()
	defer close(done)

	delay := time.Second
	for {
		if !m.aliveGen(gen) {
			break
		}
		m.mu.Lock()
		cfg, err := m.buildConfig()
		m.mu.Unlock()
		if err != nil {
			utils.Errorf("invalid profile: %v", err)
			m.setStateGen(gen, StateIdle, err.Error())
			return
		}

		started := time.Now()
		instance := client.New(cfg)
		m.mu.Lock()
		if m.generation != gen {
			m.mu.Unlock()
			instance.Shutdown()
			break
		}
		m.cur = instance
		m.online = false
		m.lastIface = ""
		m.routesSig = ""
		m.mu.Unlock()

		utils.Infof("candy client starting (tun=%s, mtu=%d)", cfg.Tun, cfg.MTU)
		m.setStateGen(gen, StateConnecting, cfg.WebSocket)
		instance.Run()

		m.mu.Lock()
		if m.cur == instance {
			m.cur = nil
		}
		stale := m.generation != gen
		stopped := m.stopped
		m.online = false
		m.mu.Unlock()

		if stale || stopped {
			break
		}
		m.setStateGen(gen, StateReconnecting, "连接已断开，正在重试")

		stable := time.Since(started) >= 30*time.Second
		if stable {
			delay = time.Second
		}
		sleep := delay * time.Duration(80+utils.RandomInt(0, 40)) / 100
		utils.Debugf("reconnect in %s", sleep)
		if !m.sleepWithStop(sleep, gen) {
			break
		}
		if !stable {
			delay *= 2
			if delay > 30*time.Second {
				delay = 30 * time.Second
			}
		}
	}
	// Only the current generation is allowed to reset the visible state.
	m.mu.Lock()
	current := m.generation == gen
	m.mu.Unlock()
	if current {
		m.setStateGen(gen, StateIdle, "")
	}
}

// buildConfig must be called with m.mu held.
func (m *Manager) buildConfig() (config.Config, error) {
	p := m.profile
	cfg := config.Config{
		Mode:        "client",
		WebSocket:   p.WebSocket,
		Password:    p.Password,
		Debug:       p.Debug,
		Name:        p.Name,
		Tun:         strings.TrimSpace(p.Tun),
		Stun:        p.Stun,
		Localhost:   p.Localhost,
		Port:        p.Port,
		Discovery:   p.Discovery,
		RouteCost:   p.RouteCost,
		MTU:         p.MTU,
		Connections: p.Connections,
		InsecureTLS: p.Insecure,
	}
	if cfg.Tun != "" {
		if _, err := core.ParseAddress(cfg.Tun); err != nil {
			return cfg, fmt.Errorf("静态 TUN 地址无效: %v", err)
		}
	}
	cfg.VMAC = utils.VirtualMAC(cfg.Name)
	cfg.Expt = utils.LoadTunAddress(cfg.Name)
	if strings.TrimSpace(p.CAPEM) != "" {
		path := filepath.Join(m.stateDir, "ca.pem")
		if err := os.MkdirAll(m.stateDir, 0o700); err != nil {
			return cfg, fmt.Errorf("创建状态目录失败: %v", err)
		}
		if err := os.WriteFile(path, []byte(p.CAPEM), 0o600); err != nil {
			return cfg, fmt.Errorf("写入 CA 证书失败: %v", err)
		}
		cfg.CAFile = path
	}
	return cfg, nil
}

func (m *Manager) sleepWithStop(delay time.Duration, gen int64) bool {
	deadline := time.Now().Add(delay)
	for {
		if !m.aliveGen(gen) {
			return false
		}
		remaining := time.Until(deadline)
		if remaining <= 0 {
			return true
		}
		step := 200 * time.Millisecond
		if remaining < step {
			step = remaining
		}
		time.Sleep(step)
	}
}

func (m *Manager) statsLoop() {
	ticker := time.NewTicker(time.Second)
	defer ticker.Stop()
	tick := 0
	for range ticker.C {
		tick++
		m.mu.Lock()
		cur := m.cur
		gen := m.generation
		m.mu.Unlock()
		if cur == nil {
			continue
		}

		cidr := cur.TunCIDR()
		iface := cur.InterfaceName()
		// A static tunnel address is known before the connection is up, so the
		// interface name is the reliable signal that the session is online.
		// Do not flip back to online after the user asked to disconnect.
		m.mu.Lock()
		wasOnline := m.online
		eligible := iface != "" && !m.stopped && m.state != StateStopping && m.state != StateIdle
		if eligible {
			m.online = true
		}
		m.mu.Unlock()
		if eligible && !wasOnline {
			detail := cidr
			if detail == "" {
				detail = iface
			}
			utils.Infof("tunnel is online: %s", detail)
			m.setStateGen(gen, StateOnline, detail)
		}

		m.mu.Lock()
		ifaceChanged := iface != "" && iface != m.lastIface
		if ifaceChanged {
			m.lastIface = iface
		}
		m.mu.Unlock()
		if ifaceChanged {
			m.emit(Event{Event: "tunnel", Data: map[string]string{
				"interface": iface,
				"cidr":      cidr,
			}})
		}

		infos := make([]RouteInfo, 0, 4)
		for _, route := range cur.Routes() {
			infos = append(infos, RouteInfo{
				Dst:    route.Dst.And(route.Mask).String(),
				Prefix: route.Mask.Prefix(),
				Next:   route.Nexthop.String(),
			})
		}
		sig := routeSignature(infos)
		m.mu.Lock()
		routesChanged := sig != m.routesSig
		m.routesSig = sig
		m.mu.Unlock()
		if routesChanged {
			m.emit(Event{Event: "routes", Data: infos})
		}

		m.emit(Event{Event: "stats", Data: m.Status()})

		// Detect a network change that invalidates the P2P mapping.
		if tick%5 == 0 {
			m.checkLocalAddress(cur)
		}
	}
}

func routeSignature(routes []RouteInfo) string {
	var b strings.Builder
	for _, r := range routes {
		fmt.Fprintf(&b, "%s/%d>%s;", r.Dst, r.Prefix, r.Next)
	}
	return b.String()
}

func (m *Manager) checkLocalAddress(cur *client.Client) {
	ip := detectLocalIPv4()
	m.mu.Lock()
	prev := m.localIP
	online := m.online
	m.localIP = ip
	m.mu.Unlock()
	if prev == "" || ip == "" || prev == ip || !online {
		return
	}
	utils.Infof("local IPv4 changed from %s to %s, reconnecting", prev, ip)
	cur.Shutdown()
}

// detectLocalIPv4 returns the physical LAN address used to notice network
// changes. Virtual and tunnel interfaces are skipped so a bridge or VPN address
// cannot trigger a reconnect loop.
func detectLocalIPv4() string {
	ifaces, err := net.Interfaces()
	if err != nil {
		return ""
	}
	fallback := ""
	for _, iface := range ifaces {
		if iface.Flags&net.FlagUp == 0 || iface.Flags&net.FlagLoopback != 0 {
			continue
		}
		name := strings.ToLower(iface.Name)
		if !isPhysicalInterface(name) {
			continue
		}
		addrs, err := iface.Addrs()
		if err != nil {
			continue
		}
		for _, addr := range addrs {
			ipNet, ok := addr.(*net.IPNet)
			if !ok || ipNet.IP.To4() == nil {
				continue
			}
			ip := ipNet.IP.String()
			if strings.HasPrefix(name, "en") {
				return ip
			}
			if fallback == "" {
				fallback = ip
			}
		}
	}
	return fallback
}

func isPhysicalInterface(name string) bool {
	prefixes := []string{
		"utun", "lo", "gif", "stf", "awdl", "llw", "anpi",
		"bridge", "ap", "ppp", "ipsec", "tun", "tap", "vmnet", "vmenet",
	}
	for _, prefix := range prefixes {
		if strings.HasPrefix(name, prefix) {
			return false
		}
	}
	return true
}
