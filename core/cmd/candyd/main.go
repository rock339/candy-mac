// SPDX-License-Identifier: GPL-3.0-or-later

// Command candyd is the privileged helper. It owns the utun device and the
// candy protocol core, and exposes a narrow control API on a Unix socket for
// the menu bar app.
package main

import (
	"flag"
	"fmt"
	"os"
	"os/signal"
	"path/filepath"
	"syscall"

	"github.com/rock339/candy-go/internal/daemon"
	"github.com/rock339/candy-go/internal/utils"
	"github.com/rock339/candy-go/internal/version"
)

const (
	defaultStateDir = "/Library/Application Support/candy-mac/state"
	defaultLogDir   = "/Library/Logs/CandyMac"
)

func main() {
	var (
		socketPath = flag.String("socket", daemon.DefaultSocketPath, "control socket path")
		stateDir   = flag.String("state-dir", defaultStateDir, "state directory for address and virtual MAC")
		logDir     = flag.String("log-dir", defaultLogDir, "log directory")
		showVer    = flag.Bool("version", false, "print version and exit")
	)
	flag.Parse()

	if *showVer {
		fmt.Println("candyd " + version.Version)
		return
	}

	utils.SetStorageRoot(filepath.Clean(*stateDir))
	if err := utils.SetupLogFile(*logDir); err != nil {
		fmt.Fprintf(os.Stderr, "open log file failed: %v\n", err)
	}
	defer utils.CloseLog()
	utils.Infof("candyd %s starting (state=%s, socket=%s)", version.Version, *stateDir, *socketPath)

	manager := daemon.NewManager(*stateDir)
	server := daemon.NewServer(manager, *socketPath, *stateDir)
	manager.SetBroadcast(server.Broadcast)

	signals := make(chan os.Signal, 1)
	signal.Notify(signals, os.Interrupt, syscall.SIGTERM, syscall.SIGHUP)

	go func() {
		sig := <-signals
		utils.Infof("received %s, shutting down", sig)
		manager.Stop()
		server.Close()
	}()

	if err := server.Run(); err != nil {
		utils.Errorf("control server stopped: %v", err)
	}
	server.Close()
	manager.Stop()
	utils.Infof("candyd stopped")
}
