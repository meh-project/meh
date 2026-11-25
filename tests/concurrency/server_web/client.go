// The client runs outside the server's memory cgroup.
package main

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"slices"
	"time"
)

const (
	connections = 4
	requests    = 250
	request     = "GET /api/users HTTP/1.1\r\nHost: localhost\r\n\r\n"
	response    = "<html><body>json:200</body></html>"
)

type result struct {
	samples []time.Duration
	err     error
}

func measure(conn net.Conn) result {
	defer conn.Close()
	reader := bufio.NewReader(conn)
	samples := make([]time.Duration, 0, requests)
	for range requests {
		if err := conn.SetDeadline(time.Now().Add(10 * time.Second)); err != nil {
			return result{err: err}
		}
		start := time.Now()
		if _, err := io.WriteString(conn, request); err != nil {
			return result{err: err}
		}
		reply, err := http.ReadResponse(reader, nil)
		if err != nil {
			return result{err: err}
		}
		body, err := io.ReadAll(reply.Body)
		closeErr := reply.Body.Close()
		elapsed := time.Since(start)
		if err := errors.Join(err, closeErr); err != nil {
			return result{err: err}
		}
		if reply.StatusCode != http.StatusOK || string(body) != response {
			return result{err: fmt.Errorf("unexpected HTTP response %s", reply.Status)}
		}
		samples = append(samples, elapsed)
	}
	return result{samples: samples}
}

func run(address string) error {
	var clients []net.Conn
	for range connections {
		conn, err := net.DialTimeout("tcp", address, 5*time.Second)
		if err != nil {
			for _, client := range clients {
				client.Close()
			}
			return err
		}
		clients = append(clients, conn)
	}
	results := make(chan result, connections)
	for _, conn := range clients {
		go func() { results <- measure(conn) }()
	}
	var samples []time.Duration
	var runErr error
	for range connections {
		result := <-results
		runErr = errors.Join(runErr, result.err)
		samples = append(samples, result.samples...)
	}
	if runErr != nil {
		return runErr
	}
	slices.Sort(samples)
	count := len(samples)
	median := (samples[(count-1)/2] + samples[count/2]) / 2
	p95 := samples[(count*95+99)/100-1]
	fmt.Printf("web_client requests=%d median_ns=%d p95_ns=%d\n", count, median.Nanoseconds(), p95.Nanoseconds())
	return nil
}

func main() {
	if len(os.Args) != 2 {
		fmt.Fprintln(os.Stderr, "usage: server-web-client HOST:PORT")
		os.Exit(2)
	}
	if err := run(os.Args[1]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
