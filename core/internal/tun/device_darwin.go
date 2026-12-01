// SPDX-License-Identifier: GPL-3.0-or-later

//go:build darwin

package tun

import (
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"strings"
	"sync"

	"github.com/rock339/candy-go/internal/core"
	"github.com/rock339/candy-go/internal/utils"
	"golang.org/x/sys/unix"
)

// The utun control socket constants are not exported by x/sys/unix.
const (
	sysprotoControl = 2
	utunOptIfname   = 2
	utunControl     = "com.apple.net.utlsocket"
	// utun prepends every packet with a 4 byte address family header.
	utunHeaderLen = 4
)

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
	copy(ctl.Name[:], utunControl)
	if err := unix.IoctlCtlInfo(fd, &ctl); err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("resolve %s: %w", utunControl, err)
	}
	if err := unix.Bind(fd, &unix.SockaddrCtl{ID: ctl.Id, Unit: 0}); err != nil {
		_ = unix.Close(fd)
		return nil, fmt.Errorf("bind utun: %w", err)
	}

	actual, err := unix.GetsockoptString(fd, sysprotoControl, utunOptIfname)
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
		if routeArgs := []string{
			"-n", "add", "-net", network.String(),
			"-netmask", net.IP(mask[:]).String(),
			"-interface", name,
		}; network != (core.IP4{}) {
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
