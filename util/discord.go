package util

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"fmt"
	"io"
	"net"
	"os"
	"path/filepath"
	"time"

	"go.uber.org/zap"
)

// robloxDiscordApp is the application Discord itself uses for Roblox, so the presence shows as Roblox
// with its icon, the same as on Windows and macOS
const robloxDiscordApp = "363445589247131668"

// discordRetry is how long to wait before looking for Discord again when it isn't running or went away
const discordRetry = 15 * time.Second

// ShowDiscordPresence tells Discord Roblox is playing, with an elapsed timer from now, until ctx ends.
// Discord drops the presence when the connection closes, so there is nothing to clear afterwards.
func ShowDiscordPresence(ctx context.Context, log *zap.Logger) {
	log = log.Named("discord")
	start := time.Now().Unix()
	for {
		if conn := dialDiscord(); conn != nil {
			stop := context.AfterFunc(ctx, func() { conn.Close() })
			if err := setActivity(conn, start); err != nil {
				if ctx.Err() == nil {
					log.Warn("failed to set presence", zap.Error(err))
				}
			} else {
				log.Info("showing presence")
				// Discord never writes unasked, so this returns when Discord or ctx closes the connection
				io.Copy(io.Discard, conn)
			}
			stop()
			conn.Close()
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(discordRetry):
		}
	}
}

// dialDiscord connects to the first Discord IPC socket it finds, including those of Flatpak and Snap installs
func dialDiscord() net.Conn {
	var dirs []string
	for _, env := range []string{"XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"} {
		if dir := os.Getenv(env); dir != "" {
			dirs = append(dirs, dir)
		}
	}
	dirs = append(dirs, "/tmp")
	subdirs := []string{
		"",
		"app/com.discordapp.Discord",
		"app/com.discordapp.DiscordCanary",
		"app/dev.vencord.Vesktop",
		".flatpak/dev.vencord.Vesktop/xdg-run",
		"snap.discord",
		"snap.discord-canary",
	}
	for _, dir := range dirs {
		for _, sub := range subdirs {
			for i := range 10 {
				path := filepath.Join(dir, sub, fmt.Sprintf("discord-ipc-%d", i))
				if conn, err := net.DialTimeout("unix", path, time.Second); err == nil {
					return conn
				}
			}
		}
	}
	return nil
}

// setActivity performs Discord's IPC handshake and sets an activity that started at start (unix seconds)
func setActivity(conn net.Conn, start int64) error {
	conn.SetDeadline(time.Now().Add(10 * time.Second))
	defer conn.SetDeadline(time.Time{})
	if err := writeFrame(conn, 0, map[string]any{"v": 1, "client_id": robloxDiscordApp}); err != nil {
		return err
	}
	if _, err := readFrame(conn); err != nil {
		return err
	}
	err := writeFrame(conn, 1, map[string]any{
		"cmd":   "SET_ACTIVITY",
		"nonce": fmt.Sprint(time.Now().UnixNano()),
		"args": map[string]any{
			"pid": os.Getpid(),
			"activity": map[string]any{
				"timestamps": map[string]any{"start": start},
			},
		},
	})
	if err != nil {
		return err
	}
	reply, err := readFrame(conn)
	if err != nil {
		return err
	}
	var parsed struct {
		Evt  string `json:"evt"`
		Data struct {
			Message string `json:"message"`
		} `json:"data"`
	}
	if err := json.Unmarshal(reply, &parsed); err != nil {
		return err
	}
	if parsed.Evt == "ERROR" {
		return fmt.Errorf("discord: %s", parsed.Data.Message)
	}
	return nil
}

// A frame is a little-endian opcode and payload length followed by the JSON payload
func writeFrame(w io.Writer, opcode uint32, payload any) error {
	data, err := json.Marshal(payload)
	if err != nil {
		return err
	}
	frame := make([]byte, 8, 8+len(data))
	binary.LittleEndian.PutUint32(frame[0:4], opcode)
	binary.LittleEndian.PutUint32(frame[4:8], uint32(len(data)))
	_, err = w.Write(append(frame, data...))
	return err
}

func readFrame(r io.Reader) ([]byte, error) {
	var header [8]byte
	if _, err := io.ReadFull(r, header[:]); err != nil {
		return nil, err
	}
	data := make([]byte, binary.LittleEndian.Uint32(header[4:8]))
	if _, err := io.ReadFull(r, data); err != nil {
		return nil, err
	}
	return data, nil
}
