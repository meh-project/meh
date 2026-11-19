package main

import (
	"context"
	"crypto/ecdh"
	"crypto/rand"
	"crypto/rsa"
	"crypto/tls"
	"crypto/x509"
	"encoding/base64"
	"encoding/binary"
	"encoding/pem"
	"fmt"
	"io"
	"log"
	"math/big"
	"net"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

func must[T any](value T, err error) T {
	if err != nil {
		log.Fatal(err)
	}
	return value
}

func main() {
	now := time.Now()
	key := must(rsa.GenerateKey(rand.Reader, 2048))
	cert := &x509.Certificate{
		SerialNumber: big.NewInt(1), DNSNames: []string{"localhost"},
		NotBefore: now.Add(-time.Hour), NotAfter: now.Add(time.Hour),
		BasicConstraintsValid: true, IsCA: true,
		KeyUsage:    x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign,
		ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der := must(x509.CreateCertificate(rand.Reader, cert, cert, &key.PublicKey, key))
	pemPath := os.Args[1]
	if err := os.WriteFile(pemPath, pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: der}), 0600); err != nil {
		log.Fatal(err)
	}
	curve := ecdh.P256()
	scalar := make([]byte, 32)
	scalar[31] = 1
	private := must(curve.NewPrivateKey(scalar))
	var pub, secret []byte
	for n := uint32(2); ; n++ {
		binary.BigEndian.PutUint32(scalar[28:], n)
		peer := must(curve.NewPrivateKey(scalar)).PublicKey()
		pub, secret = peer.Bytes(), must(private.ECDH(peer))
		if secret[0] == 0 {
			break
		}
	}
	for _, test := range []struct {
		label   string
		version uint16
		group   tls.CurveID
	}{
		{"TLS 1.2 P-256", tls.VersionTLS12, tls.CurveP256},
		{"TLS 1.2 X25519", tls.VersionTLS12, tls.X25519},
		{"TLS 1.3 P-256", tls.VersionTLS13, tls.CurveP256},
		{"TLS 1.3 X25519", tls.VersionTLS13, tls.X25519},
	} {
		listener := must(tls.Listen("tcp4", "127.0.0.1:0", &tls.Config{
			Certificates: []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: key}},
			MinVersion:   test.version, MaxVersion: test.version, CurvePreferences: []tls.CurveID{test.group},
			CipherSuites: []uint16{tls.TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256},
		}))
		served := make(chan error, 1)
		go func() {
			conn, err := listener.Accept()
			if err != nil {
				served <- err
				return
			}
			defer conn.Close()
			conn.SetDeadline(time.Now().Add(20 * time.Second))
			request := make([]byte, 4)
			if _, err := io.ReadFull(conn, request); err != nil {
				served <- err
				return
			}
			if string(request) != "ping" {
				served <- fmt.Errorf("unexpected request %q", request)
				return
			}
			_, err = conn.Write([]byte("pong"))
			served <- err
		}()
		ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
		port := strconv.Itoa(listener.Addr().(*net.TCPAddr).Port)
		client := exec.CommandContext(ctx, os.Args[2], port, pemPath, base64.StdEncoding.EncodeToString(pub), base64.StdEncoding.EncodeToString(secret))
		client.Env = append(client.Environ(), "MEH_TLS_DEBUG=1")
		output, err := client.CombinedOutput()
		cancel()
		listener.Close()
		if err != nil {
			log.Fatalf("%s: %v\n%s", test.label, err, output)
		}
		if err := <-served; err != nil {
			log.Fatalf("%s: %v", test.label, err)
		}
		if !strings.Contains(string(output), "TLS connection established with "+tls.VersionName(test.version)+"\n") {
			log.Fatalf("%s: wrong version in client diagnostics\n%s", test.label, output)
		}
		fmt.Println(test.label, "passed")
	}
}
