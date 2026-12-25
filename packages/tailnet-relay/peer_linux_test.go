package main

import (
	"net"
	"os"
	"testing"
	"time"

	"golang.org/x/sys/unix"

	"github.com/whexy/dotfiles/packages/tailnet-relay/internal/sockdiag"
)

func TestPeerUIDOfOwnConnection(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	client, err := net.Dial("tcp", ln.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer client.Close()
	conn, err := ln.Accept()
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()

	uid, err := peerUID(conn)
	if err != nil {
		t.Fatal(err)
	}
	if uid != uint32(os.Getuid()) {
		t.Fatalf("peer uid %d, want %d", uid, os.Getuid())
	}
}

// finAcked outlasts the kernel's delayed ACK (at most 200 ms). Once its FIN is
// acknowledged, a closed socket is reported as uid 0's whoever owned it.
const finAcked = 300 * time.Millisecond

func TestPeerUIDOfClosedClient(t *testing.T) {
	for name, closeClient := range map[string]func(*net.TCPConn){
		// The kernel keeps the closed socket, without an owner, to finish
		// the shutdown.
		"closed": func(c *net.TCPConn) { c.Close() },
		// Lingering for no time resets the connection and frees the socket.
		"reset": func(c *net.TCPConn) { c.SetLinger(0); c.Close() },
	} {
		t.Run(name, func(t *testing.T) {
			ln, err := net.Listen("tcp", "127.0.0.1:0")
			if err != nil {
				t.Fatal(err)
			}
			defer ln.Close()
			client, err := net.Dial("tcp", ln.Addr().String())
			if err != nil {
				t.Fatal(err)
			}
			conn, err := ln.Accept()
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			closeClient(client.(*net.TCPConn))

			if uid, err := peerUID(conn); err == nil {
				t.Errorf("client attributed to uid %d right after closing", uid)
			}
			time.Sleep(finAcked)
			if uid, err := peerUID(conn); err == nil {
				t.Errorf("client attributed to uid %d in TIME_WAIT", uid)
			}
		})
	}
}

// A client that has only finished sending still waits for its answer.
func TestPeerUIDOfHalfClosedClient(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	client, err := net.Dial("tcp", ln.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	defer client.Close()
	conn, err := ln.Accept()
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if err := client.(*net.TCPConn).CloseWrite(); err != nil {
		t.Fatal(err)
	}
	time.Sleep(finAcked)

	uid, err := peerUID(conn)
	if err != nil {
		t.Fatal(err)
	}
	if uid != uint32(os.Getuid()) {
		t.Fatalf("peer uid %d, want %d", uid, os.Getuid())
	}
}

// The kernel answers for a missing connection with a listener on its port.
func TestPeerUIDIgnoresListenerOnClientPort(t *testing.T) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	other := &net.TCPAddr{IP: net.IPv4(127, 0, 0, 1), Port: 1}

	if uid, err := sockdiag.Owner(ln.Addr().(*net.TCPAddr), other); err == nil {
		t.Fatalf("missing connection attributed to uid %d", uid)
	}
}

// A dual-stack client reaches an IPv4 port from an IPv6 socket.
func TestPeerUIDOfMappedClient(t *testing.T) {
	ln, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer ln.Close()
	fd, err := unix.Socket(unix.AF_INET6, unix.SOCK_STREAM|unix.SOCK_CLOEXEC, 0)
	if err != nil {
		t.Skipf("no IPv6: %v", err)
	}
	defer unix.Close(fd)
	to := &unix.SockaddrInet6{Port: ln.Addr().(*net.TCPAddr).Port}
	copy(to.Addr[:], net.IPv4(127, 0, 0, 1).To16())
	if err := unix.Connect(fd, to); err != nil {
		t.Fatal(err)
	}
	conn, err := ln.Accept()
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()

	uid, err := peerUID(conn)
	if err != nil {
		t.Fatal(err)
	}
	if uid != uint32(os.Getuid()) {
		t.Fatalf("peer uid %d, want %d", uid, os.Getuid())
	}
}

// A relay running as root must not take another user's closed connection for
// its own.
func TestRootRelayRefusesClosedClient(t *testing.T) {
	if os.Getuid() == 0 {
		t.Skip("the client must not be root")
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	client, err := net.Dial("tcp", ln.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	if _, err := client.Write([]byte("request")); err != nil {
		t.Fatal(err)
	}
	client.Close()
	time.Sleep(finAcked)

	// Accept returns only once a connection is admitted or the listener closes.
	stop := time.AfterFunc(500*time.Millisecond, func() { ln.Close() })
	defer stop.Stop()
	if conn, err := (ownerOnly{ln, 0, "test"}).Accept(); err == nil {
		conn.Close()
		t.Fatal("another user's closed connection was admitted as root's")
	}
}

func TestLoadConfigRejectsNonLoopbackListener(t *testing.T) {
	path := t.TempDir() + "/config.json"
	body := `{"hostname":"h","stateDir":"/tmp/s","forwards":[{"name":"a","listen":"0.0.0.0:1","upstream":"https://a.example"}]}`
	if err := os.WriteFile(path, []byte(body), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := loadConfig(path); err == nil {
		t.Fatal("0.0.0.0 accepted")
	}
}

func TestLoadConfigRejectsBadProxy(t *testing.T) {
	for name, body := range map[string]string{
		"non-loopback proxy":  `{"hostname":"h","stateDir":"/tmp/s","proxy":"0.0.0.0:2","forwards":[{"name":"a","listen":"127.0.0.1:1","upstream":"https://a.example"}]}`,
		"forward named proxy": `{"hostname":"h","stateDir":"/tmp/s","proxy":"127.0.0.1:2","forwards":[{"name":"proxy","listen":"127.0.0.1:1","upstream":"https://a.example"}]}`,
	} {
		path := t.TempDir() + "/config.json"
		if err := os.WriteFile(path, []byte(body), 0o600); err != nil {
			t.Fatal(err)
		}
		if _, err := loadConfig(path); err == nil {
			t.Errorf("%s accepted", name)
		}
	}
}

func TestLoadConfigRejectsBadServe(t *testing.T) {
	const head = `{"hostname":"h","stateDir":"/tmp/s","forwards":[{"name":"a","listen":"127.0.0.1:1","upstream":"https://a.example"}],`
	for name, serves := range map[string]string{
		"non-loopback target": `"serves":[{"name":"ssh","port":22,"target":"10.0.0.1:22"}]}`,
		"unset port":          `"serves":[{"name":"ssh","target":"127.0.0.1:22"}]}`,
		"shared port":         `"serves":[{"name":"ssh","port":22,"target":"127.0.0.1:22"},{"name":"b","port":22,"target":"127.0.0.1:23"}]}`,
		"name of a forward":   `"serves":[{"name":"a","port":22,"target":"127.0.0.1:22"}]}`,
	} {
		path := t.TempDir() + "/config.json"
		if err := os.WriteFile(path, []byte(head+serves), 0o600); err != nil {
			t.Fatal(err)
		}
		if _, err := loadConfig(path); err == nil {
			t.Errorf("%s accepted", name)
		}
	}
}
