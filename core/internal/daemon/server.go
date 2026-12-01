// SPDX-License-Identifier: GPL-3.0-or-later

package daemon

import (
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"sync"
	"time"

	"github.com/rock339/candy-go/internal/utils"
	"golang.org/x/sys/unix"
)

const (
	// HelperLabel is the launchd service label shared with the packaging files.
	HelperLabel = "com.rock339.candy.helper"
	// DefaultSocketPath is where the UI connects.
	DefaultSocketPath = "/var/run/com.rock339.candy.helper.sock"
	// plistPath is the launchd job installed by the package.
	plistPath = "/Library/LaunchDaemons/" + HelperLabel + ".plist"
)

// Server accepts control connections on a Unix domain socket. Access is
// limited to root and the console user; every command is handled here so the
// privileged daemon never exposes a generic shell.
type Server struct {
	manager    *Manager
	socketPath string
	stateDir   string

	mu       sync.Mutex
	listener *net.UnixListener
	clients  map[*clientConn]struct{}
}

type clientConn struct {
	conn *net.UnixConn

	writeMu     sync.Mutex
	logsEnabled bool
}

// NewServer creates a control server for the given manager.
func NewServer(manager *Manager, socketPath, stateDir string) *Server {
	return &Server{
		manager:    manager,
		socketPath: socketPath,
		stateDir:   stateDir,
		clients:    make(map[*clientConn]struct{}),
	}
}

// Run listens for control connections and blocks until the listener closes.
func (s *Server) Run() error {
	if err := os.MkdirAll(filepath.Dir(s.socketPath), 0o755); err != nil {
		return err
	}
	// A stale socket from a previous crash would make Listen fail.
	_ = os.Remove(s.socketPath)

	addr := &net.UnixAddr{Name: s.socketPath, Net: "unix"}
	listener, err := net.ListenUnix("unix", addr)
	if err != nil {
		return fmt.Errorf("listen %s: %w", s.socketPath, err)
	}
	if err := os.Chmod(s.socketPath, 0o666); err != nil {
		utils.Warnf("chmod control socket failed: %v", err)
	}

	s.mu.Lock()
	s.listener = listener
	s.mu.Unlock()
	utils.Infof("control socket ready at %s", s.socketPath)

	for {
		conn, err := listener.AcceptUnix()
		if err != nil {
			s.mu.Lock()
			closed := s.listener == nil
			s.mu.Unlock()
			if closed || errors.Is(err, net.ErrClosed) {
				return nil
			}
			utils.Warnf("accept control connection failed: %v", err)
			continue
		}
		go s.serve(conn)
	}
}

// Close closes the listener and removes the socket file.
func (s *Server) Close() {
	s.mu.Lock()
	listener := s.listener
	s.listener = nil
	clients := make([]*clientConn, 0, len(s.clients))
	for c := range s.clients {
		clients = append(clients, c)
	}
	s.clients = make(map[*clientConn]struct{})
	s.mu.Unlock()

	if listener != nil {
		_ = listener.Close()
	}
	for _, c := range clients {
		_ = c.conn.Close()
	}
	_ = os.Remove(s.socketPath)
}

// Broadcast pushes an event to every connected client.
func (s *Server) Broadcast(event Event) {
	s.mu.Lock()
	targets := make([]*clientConn, 0, len(s.clients))
	for c := range s.clients {
		if event.Event == "log" && !c.logsEnabled {
			continue
		}
		targets = append(targets, c)
	}
	s.mu.Unlock()

	for _, c := range targets {
		c.write(event)
	}
}

func (s *Server) serve(conn *net.UnixConn) {
	cred, err := peerCredentials(conn)
	if err != nil {
		utils.Warnf("reject control connection: cannot read peer credentials: %v", err)
		_ = conn.Close()
		return
	}
	if !allowedCred(cred) {
		utils.Warnf("reject control connection from uid=%d gid=%d groups=%v", cred.uid, cred.gid, cred.groups)
		_ = conn.Close()
		return
	}

	c := &clientConn{conn: conn}
	s.mu.Lock()
	s.clients[c] = struct{}{}
	s.mu.Unlock()
	defer func() {
		s.mu.Lock()
		delete(s.clients, c)
		s.mu.Unlock()
		_ = conn.Close()
	}()

	decoder := json.NewDecoder(conn)
	for {
		var req Request
		if err := decoder.Decode(&req); err != nil {
			return
		}
		s.handle(c, req)
	}
}

func (s *Server) handle(c *clientConn, req Request) {
	switch req.Method {
	case "status":
		c.write(Response{ID: req.ID, OK: true, Result: s.manager.Status()})

	case "connect":
		var params ConnectParams
		if err := json.Unmarshal(req.Params, &params); err != nil {
			c.fail(req.ID, "参数格式错误: "+err.Error())
			return
		}
		if err := s.manager.Connect(params.Profile); err != nil {
			c.fail(req.ID, err.Error())
			return
		}
		c.write(Response{ID: req.ID, OK: true})

	case "disconnect":
		s.manager.Disconnect()
		c.write(Response{ID: req.ID, OK: true})

	case "logs.subscribe":
		s.mu.Lock()
		c.logsEnabled = true
		s.mu.Unlock()
		c.write(Response{ID: req.ID, OK: true, Result: LogsResult{Entries: s.manager.Logs(100)}})

	case "logs.since":
		var params LogsSinceParams
		if len(req.Params) > 0 {
			_ = json.Unmarshal(req.Params, &params)
		}
		c.write(Response{ID: req.ID, OK: true, Result: LogsResult{Entries: s.manager.Logs(params.Limit)}})

	case "diagnose":
		c.write(Response{ID: req.ID, OK: true, Result: s.manager.Diagnose()})

	case "peers":
		c.write(Response{ID: req.ID, OK: true, Result: s.manager.Peers()})

	case "ping":
		c.write(Response{ID: req.ID, OK: true})

	case "uninstall":
		c.write(Response{ID: req.ID, OK: true})
		go s.uninstall()

	default:
		c.fail(req.ID, "未知命令: "+req.Method)
	}
}

// uninstall stops the session and removes the daemon, its launchd job and the
// runtime state. The UI calls it only after an explicit user confirmation.
func (s *Server) uninstall() {
	utils.Infof("uninstall requested, stopping helper")
	time.Sleep(200 * time.Millisecond)
	s.manager.Stop()

	_ = exec.Command("/bin/launchctl", "bootout", "system", plistPath).Run()
	_ = os.Remove(plistPath)
	if exe, err := os.Executable(); err == nil {
		_ = os.Remove(exe)
	}
	_ = os.Remove(s.socketPath)
	_ = os.RemoveAll(s.stateDir)
	utils.Infof("helper removed, exiting")
	os.Exit(0)
}

func (c *clientConn) write(value any) {
	data, err := json.Marshal(value)
	if err != nil {
		return
	}
	data = append(data, '\n')

	c.writeMu.Lock()
	defer c.writeMu.Unlock()
	_ = c.conn.SetWriteDeadline(time.Now().Add(3 * time.Second))
	_, _ = c.conn.Write(data)
}

func (c *clientConn) fail(id int64, msg string) {
	c.write(Response{ID: id, OK: false, Error: msg})
}

// peerCred is the subset of xucred needed to authorize a control client.
type peerCred struct {
	uid    uint32
	gid    uint32
	groups []uint32
}

// peerCredentials returns the effective uid/gid and supplementary groups of
// the process on the other end.
func peerCredentials(conn *net.UnixConn) (peerCred, error) {
	raw, err := conn.SyscallConn()
	if err != nil {
		return peerCred{}, err
	}
	var cred peerCred
	var credErr error
	if err := raw.Control(func(fd uintptr) {
		xucred, err := unix.GetsockoptXucred(int(fd), unix.SOL_LOCAL, unix.LOCAL_PEERCRED)
		if err != nil {
			credErr = err
			return
		}
		cred.uid = xucred.Uid
		// Xucred has no gid field on darwin; the first supplementary group is
		// the primary group in practice.
		count := int(xucred.Ngroups)
		if count < 0 {
			count = 0
		}
		if count > len(xucred.Groups) {
			count = len(xucred.Groups)
		}
		if count > 0 {
			cred.groups = append(cred.groups, xucred.Groups[:count]...)
			cred.gid = cred.groups[0]
		}
	}); err != nil {
		return peerCred{}, err
	}
	return cred, credErr
}

// adminGID is the macOS admin group. Allowing it keeps the helper usable when
// /dev/console is owned by root (SSH sessions, fast user switching).
const adminGID uint32 = 80

// allowedCred permits root, the console user, and members of the admin group.
func allowedCred(cred peerCred) bool {
	if cred.uid == 0 || cred.gid == adminGID {
		return true
	}
	for _, gid := range cred.groups {
		if gid == adminGID {
			return true
		}
	}
	console, err := consoleUID()
	if err != nil {
		utils.Warnf("cannot determine console user: %v", err)
		return false
	}
	return cred.uid == console
}

func consoleUID() (uint32, error) {
	info, err := os.Stat("/dev/console")
	if err != nil {
		return 0, err
	}
	stat, ok := info.Sys().(*unix.Stat_t)
	if !ok {
		return 0, errors.New("unexpected stat type for /dev/console")
	}
	return stat.Uid, nil
}
