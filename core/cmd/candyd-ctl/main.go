// SPDX-License-Identifier: GPL-3.0-or-later

// Command candyd-ctl is a tiny control client used to debug the daemon before
// the GUI is available. It speaks the same NDJSON protocol as the app.
package main

import (
	"bufio"
	"encoding/json"
	"flag"
	"fmt"
	"net"
	"os"
	"time"

	"github.com/rock339/candy-go/internal/daemon"
)

func main() {
	var (
		socket  = flag.String("socket", daemon.DefaultSocketPath, "control socket path")
		method  = flag.String("method", "status", "command to send")
		params  = flag.String("params", "", "JSON parameters")
		follow  = flag.Bool("follow", false, "keep printing events after the response")
		timeout = flag.Duration("timeout", 5*time.Second, "connection timeout")
	)
	flag.Parse()

	conn, err := net.DialTimeout("unix", *socket, *timeout)
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	defer conn.Close()

	req := daemon.Request{ID: 1, Method: *method}
	if *params != "" {
		req.Params = json.RawMessage(*params)
	}
	if err := json.NewEncoder(conn).Encode(req); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}

	lines := bufio.NewScanner(conn)
	lines.Buffer(make([]byte, 64*1024), 4*1024*1024)
	for lines.Scan() {
		var envelope struct {
			Event string          `json:"event"`
			Data  json.RawMessage `json:"data"`
		}
		if err := json.Unmarshal(lines.Bytes(), &envelope); err != nil {
			fmt.Println(lines.Text())
			continue
		}
		if envelope.Event != "" {
			if !*follow {
				continue
			}
			fmt.Printf("[event %s] %s\n", envelope.Event, string(envelope.Data))
			continue
		}
		fmt.Println(pretty(lines.Bytes()))
		if !*follow {
			return
		}
	}
}

func pretty(data []byte) string {
	var buf map[string]any
	if err := json.Unmarshal(data, &buf); err != nil {
		return string(data)
	}
	out, err := json.MarshalIndent(buf, "", "  ")
	if err != nil {
		return string(data)
	}
	return string(out)
}
