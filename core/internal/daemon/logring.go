// SPDX-License-Identifier: GPL-3.0-or-later

package daemon

import (
	"sync"
	"time"
)

const logRingSize = 500

// LogRing keeps the most recent log lines in memory so a client that connects
// later can still show recent history.
type LogRing struct {
	mu      sync.Mutex
	entries []LogEntry
}

func newLogRing() *LogRing { return &LogRing{} }

// Append stores one line, dropping the oldest entry when the ring is full.
func (r *LogRing) Append(level, line string) LogEntry {
	entry := LogEntry{
		Time:  time.Now().Format(time.RFC3339),
		Level: level,
		Line:  line,
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(r.entries) >= logRingSize {
		copy(r.entries, r.entries[1:])
		r.entries[len(r.entries)-1] = entry
		return entry
	}
	r.entries = append(r.entries, entry)
	return entry
}

// Recent returns up to limit entries, oldest first.
func (r *LogRing) Recent(limit int) []LogEntry {
	if limit <= 0 || limit > logRingSize {
		limit = 200
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	start := len(r.entries) - limit
	if start < 0 {
		start = 0
	}
	out := make([]LogEntry, len(r.entries)-start)
	copy(out, r.entries[start:])
	return out
}
