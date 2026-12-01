// SPDX-License-Identifier: GPL-3.0-or-later

//go:build darwin

package tun

import (
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
	"unsafe"

	"github.com/rock339/candy-go/internal/core"
	"github.com/rock339/candy-go/internal/utils"
	"golang.org/x/sys/unix"
)

// The utun control socket constants are not exported by x/sys/unix.
const (
	sysprotoControl = 2
	utunOptIfname   = 2
	// utun prepends every packet with a 4 byte address family header.
	utunHeaderLen = 4
)

// utunControlNames differ between macOS releases and environments.
// com.apple.net.utun_control is the classic kernel control; utlsocket is used
// by some newer builds. Probe in order and use the first registered one.
var utunControlNames = []string{
	"com.apple.net.utun_control",
	"com.apple.net.utlsocket",
	"com.apple.net.utun",
}

var errNoUtunSocket = errors.New("utun control socket is unavailable")

type darwinDevice struct {
	fd   int
	name string

	writeMu sync.Mutex
	scratch []byte
}

// createDevice opens a utun control socket. The kernel assigns the interface
// name (utunN); the requested name is only used for logging and state keys.
func createDevice(name string, mtu int) (device, error) {
	fd, err := unix.Socket(unix.AF_SYSTEM, unix.SOCK_DGRAM, sysprotoControl)
	if err != nil {
		return nil, fmt.Errorf("open utun control socket: %w", err)
	}

	ctl := unix.CtlInfo{}
	var lastErr error
	resolved := false
	for _, controlName := range utunControlNames {
		candidate := unix.CtlInfo{}
		copy(candidate.Name[:], controlName)
		if err := unix.IoctlCtlInfo(fd, &candidate); err != nil {
			lastErr = err
			continue
		}
		ctl = candidate
		resolved = true
		utils.Debugf("utun control %s id=%d", controlName, candidate.Id)
		break
	}
	if !resolved {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("resolve utun control: %w", lastErr)
	}
	// PF_SYSTEM clients attach to the kernel control with connect(); bind() is
	// the server-side registration API and silently leaves the socket detached
	// (getsockopt then fails with EINVAL).
	if err := unix.Connect(fd, &unix.SockaddrCtl{ID: ctl.Id, Unit: 0}); err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("connect utun: %w", err)
	}

	actual, err := utunInterfaceName(fd)
	if err != nil || actual == "" {
		_ = unix.Close(fd)
		if err == nil {
			err = errNoUtunSocket
		}
		return nil, fmt.Errorf("read utun interface name: %w", err)
	}
	if err := unix.SetNonblock(fd, true); err != nil {
		_ = unix.Close(fd)
		return nil, err
	}

	utils.Infof("utun interface %s created (requested %s, mtu %d)", actual, name, mtu)
	return &darwinDevice{fd: fd, name: actual}, nil
}

func (d *darwinDevice) Name() string { return d.name }

// utunInterfaceName reads UTUN_OPT_IFNAME with a fixed 16 byte buffer.
// GetsockoptString uses a variable length buffer, which the utun kernel
// control rejects with EINVAL on macOS.
func utunInterfaceName(fd int) (string, error) {
	var buffer [16]byte
	length := uint32(len(buffer))
	_, _, errno := syscall.Syscall6(
		syscall.SYS_GETSOCKOPT,
		uintptr(fd),
		uintptr(sysprotoControl),
		uintptr(utunOptIfname),
		uintptr(unsafe.Pointer(&buffer[0])),
		uintptr(unsafe.Pointer(&length)),
		0,
	)
	if errno != 0 {
		return "", errno
	}
	size := int(length)
	if size > len(buffer) {
		size = len(buffer)
	}
	name := strings.TrimRight(string(buffer[:size]), "\x00")
	if name == "" {
		return "", errNoUtunSocket
	}
	return name, nil
}

func (d *darwinDevice) ReadPacket(buffer []byte) (int, error) {
	fds := []unix.PollFd{{Fd: int32(d.fd), Events: unix.POLLIN}}
	for {
		ready, err := unix.Poll(fds, 1000)
		if err != nil {
			if err == unix.EINTR {
				continue
			}
			return 0, err
		}
		if ready == 0 {
			return 0, nil
		}
		if fds[0].Revents&unix.POLLNVAL != 0 {
			return 0, os.ErrClosed
		}
		if fds[0].Revents&(unix.POLLIN|unix.POLLERR|unix.POLLHUP) == 0 {
			continue
		}
		n, err := unix.Read(d.fd, buffer)
		if err == unix.EAGAIN || err == unix.EWOULDBLOCK {
			return 0, nil
		}
		if err != nil {
			return 0, err
		}
		if n <= utunHeaderLen {
			// A bare address family header carries no payload.
			return 0, nil
		}
		// Strip the 4 byte AF header in place so the caller sees a raw IPv4
		// packet, matching the Linux device contract.
		copy(buffer, buffer[utunHeaderLen:n])
		return n - utunHeaderLen, nil
	}
}

func (d *darwinDevice) WritePacket(packet []byte) error {
	if len(packet) < core.IPv4HeaderLen {
		return nil
	}
	d.writeMu.Lock()
	defer d.writeMu.Unlock()

	need := len(packet) + utunHeaderLen
	if cap(d.scratch) < need {
		d.scratch = make([]byte, need)
	}
	frame := d.scratch[:need]
	// AF_INET in network byte order, then the raw IP packet.
	frame[0], frame[1], frame[2], frame[3] = 0, 0, 0, unix.AF_INET
	copy(frame[utunHeaderLen:], packet)
	_, err := unix.Write(d.fd, frame)
	if err == unix.EAGAIN || err == unix.EWOULDBLOCK {
		// The interface queue is full; drop the packet like a congested link.
		return nil
	}
	return err
}

func (d *darwinDevice) Close() error { return unix.Close(d.fd) }

// configureDevice applies the tunnel address, netmask, MTU and UP flag. ifconfig
// is used because the tunnel name is only known at runtime and the command is
// the stable, documented interface for these settings on macOS.
func configureDevice(name string, ip, mask core.IP4, mtu int) error {
	if name == "" {
		return errors.New("empty utun interface name")
	}
	if mtu <= 0 {
		mtu = 1400
	}
	args := []string{
		name, "inet", ip.String(), ip.String(),
		"netmask", net.IP(mask[:]).String(),
		"mtu", fmt.Sprintf("%d", mtu),
		"up",
	}
	if out, err := exec.Command("/sbin/ifconfig", args...).CombinedOutput(); err != nil {
		return fmt.Errorf("ifconfig %s failed: %v: %s", name, err, strings.TrimSpace(string(out)))
	}

	// utun is a point-to-point interface, so the address alone does not create
	// a route for the tunnel subnet. Add it explicitly; without it packets to
	// peers in the same virtual subnet never reach the interface.
	prefix := mask.Prefix()
	if prefix > 0 && prefix < 32 {
		network := ip.And(mask)
		if network != (core.IP4{}) {
			// A conflicting VPN or bridge on the same subnet would silently
			// steal traffic; fail with an actionable error instead.
			if err := checkRouteConflict(network.String(), prefix, name); err != nil {
				return err
			}
			routeArgs := []string{
				"-n", "add", "-net", network.String(),
				"-netmask", net.IP(mask[:]).String(),
				"-interface", name,
			}
			out, err := exec.Command("/sbin/route", routeArgs...).CombinedOutput()
			if err != nil {
				text := strings.TrimSpace(string(out))
				if !strings.Contains(text, "exists") {
					return fmt.Errorf("route add %s/%d failed: %v: %s", network.String(), prefix, err, text)
				}
			}
		}
	}
	return nil
}

// addSystemRoute installs a route for a subnet pushed by the server. The
// next hop is already encapsulated by the TUN module, so the kernel only needs
// to hand the subnet to this interface.
func addSystemRoute(name string, entry core.SysRouteEntry) error {
	if name == "" {
		utils.Warnf("skip route %s/%d: utun interface is not ready", entry.Dst.String(), entry.Mask.Prefix())
		return nil
	}
	dst := entry.Dst.And(entry.Mask)
	prefix := entry.Mask.Prefix()
	mask := net.IP(entry.Mask[:]).String()

	if err := checkRouteConflict(dst.String(), prefix, name); err != nil {
		return err
	}

	args := []string{"-n", "add"}
	if prefix == 32 {
		args = append(args, "-host", dst.String())
	} else {
		args = append(args, "-net", dst.String(), "-netmask", mask)
	}
	args = append(args, "-interface", name)

	out, err := exec.Command("/sbin/route", args...).CombinedOutput()
	if err != nil {
		text := strings.TrimSpace(string(out))
		// Re-adding an existing route is not a failure; the server may push
		// the same entry more than once.
		if strings.Contains(text, "File exists") || strings.Contains(text, "exists") {
			return nil
		}
		return fmt.Errorf("route add %s/%d failed: %v: %s", dst.String(), prefix, err, text)
	}
	return nil
}

type routeSnapshot struct {
	at     time.Time
	owners map[string]string
}

var routeTableCache struct {
	sync.Mutex
	snapshot routeSnapshot
}

// checkRouteConflict fails when the network is already routed to a different
// interface. A conflicting VPN or bridge on the same subnet would silently
// steal traffic, so the client stops with an actionable message instead.
func checkRouteConflict(network string, prefix int, self string) error {
	owners := routeOwners()
	if len(owners) == 0 {
		return nil
	}
	owner, ok := owners[fmt.Sprintf("%s/%d", network, prefix)]
	if !ok || owner == "" || owner == self {
		return nil
	}
	return fmt.Errorf("网段 %s/%d 已被接口 %s 占用，请先删除冲突路由后重试", network, prefix, owner)
}

// routeOwners snapshots the IPv4 routing table, cached briefly because a
// connect can push several routes in a row.
func routeOwners() map[string]string {
	routeTableCache.Lock()
	defer routeTableCache.Unlock()
	if time.Since(routeTableCache.snapshot.at) < 2*time.Second && routeTableCache.snapshot.owners != nil {
		return routeTableCache.snapshot.owners
	}
	out, err := exec.Command("/usr/sbin/netstat", "-rn", "-f", "inet").Output()
	if err != nil {
		utils.Warnf("read IPv4 routing table failed: %v", err)
		return nil
	}
	owners := parseRouteTable(string(out))
	routeTableCache.snapshot = routeSnapshot{at: time.Now(), owners: owners}
	return owners
}

// parseRouteTable maps "network/prefix" to the owning interface. BSD netstat
// abbreviates networks as A, A.B or A.B.C without a prefix, which means /8,
// /16 and /24 respectively.
func parseRouteTable(text string) map[string]string {
	owners := make(map[string]string)
	for _, line := range strings.Split(text, "\n") {
		fields := strings.Fields(line)
		if len(fields) < 4 || fields[0] == "Destination" {
			continue
		}
		network, prefix, ok := normalizeRouteDestination(fields[0])
		if !ok {
			continue
		}
		iface := fields[3]
		if iface == "" || iface == "Netif" {
			continue
		}
		owners[fmt.Sprintf("%s/%d", network, prefix)] = iface
	}
	return owners
}

func normalizeRouteDestination(dest string) (string, int, bool) {
	if dest == "default" {
		return "", 0, false
	}
	base := dest
	prefix := -1
	if index := strings.IndexByte(dest, '/'); index >= 0 {
		base = dest[:index]
		value, err := strconv.Atoi(dest[index+1:])
		if err != nil || value < 0 || value > 32 {
			return "", 0, false
		}
		prefix = value
	}

	parts := strings.Split(base, ".")
	if prefix < 0 {
		switch len(parts) {
		case 1:
			prefix = 8
		case 2:
			prefix = 16
		case 3:
			prefix = 24
		case 4:
			prefix = 32
		default:
			return "", 0, false
		}
	}
	for len(parts) < 4 {
		parts = append(parts, "0")
	}
	ip := net.ParseIP(strings.Join(parts, "."))
	if ip == nil || ip.To4() == nil {
		return "", 0, false
	}
	network := ip.To4().Mask(net.CIDRMask(prefix, 32))
	return network.String(), prefix, true
}
