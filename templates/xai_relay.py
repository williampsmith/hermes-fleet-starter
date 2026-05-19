#!/usr/bin/env python3
"""Tiny TCP relay used to bridge an OAuth loopback callback into a container.

Background: Hermes' OAuth flows for xAI (and similar providers) bind a
loopback HTTP server on 127.0.0.1:<port> *inside* the container's network
namespace. The browser on the operator's laptop redirects to that port,
which is unreachable from the host without a relay.

This script listens on the container's external interface (typically the
docker bridge IP, e.g. 172.16.1.2) and forwards each accepted connection
to 127.0.0.1:<port> inside the container. Combined with an SSH local-
forward `ssh -L <port>:<container-ip>:<port> root@<host>` from the
operator's laptop, the laptop browser can then reach the in-container
listener.

Usage:
    python3 xai_relay.py <bind_ip> <port>

Example:
    python3 xai_relay.py 172.16.1.2 56121

Started and torn down by lib/oauth_login.sh; not intended to run unattended.
"""
import socket
import sys
import threading


def pump(src: socket.socket, dst: socket.socket) -> None:
    try:
        while True:
            data = src.recv(4096)
            if not data:
                break
            dst.sendall(data)
    except Exception:
        pass
    finally:
        for s in (src, dst):
            try:
                s.shutdown(socket.SHUT_RDWR)
            except Exception:
                pass


def handle(client: socket.socket, target: tuple[str, int]) -> None:
    try:
        upstream = socket.create_connection(target, timeout=5)
    except Exception as e:
        print(f"relay: target unavailable ({e}); closing client", flush=True)
        client.close()
        return
    threading.Thread(target=pump, args=(client, upstream), daemon=True).start()
    pump(upstream, client)
    for s in (client, upstream):
        try:
            s.close()
        except Exception:
            pass


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: xai_relay.py <bind_ip> <port>", file=sys.stderr)
        return 2
    bind_ip, port_s = sys.argv[1], sys.argv[2]
    try:
        port = int(port_s)
    except ValueError:
        print(f"invalid port: {port_s}", file=sys.stderr)
        return 2

    listen = (bind_ip, port)
    target = ("127.0.0.1", port)

    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind(listen)
    s.listen(8)
    print(f"relay listening {listen[0]}:{listen[1]} -> {target[0]}:{target[1]}", flush=True)
    try:
        while True:
            c, _ = s.accept()
            threading.Thread(target=handle, args=(c, target), daemon=True).start()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
