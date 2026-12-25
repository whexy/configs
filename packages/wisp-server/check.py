"""Start the installed server and echo data through it over TCP and UDP."""

import os
import signal
import socket
import struct
import subprocess
import sys
import threading
import time

from websockets.exceptions import WebSocketException
from websockets.sync.client import connect

CONNECT, DATA = 1, 2
TCP, UDP = 1, 2


def echo_tcp(listener):
    conn, _ = listener.accept()
    conn.sendall(conn.recv(100))


def echo_udp(sock):
    data, peer = sock.recvfrom(100)
    sock.sendto(data, peer)


def open_client(port):
    deadline = time.monotonic() + 30
    while True:
        try:
            return connect(f"ws://127.0.0.1:{port}/", proxy=None)
        except (OSError, WebSocketException):
            if time.monotonic() > deadline:
                raise
            time.sleep(0.1)


def main():
    tcp = socket.create_server(("127.0.0.1", 0))
    udp = socket.socket(type=socket.SOCK_DGRAM)
    udp.bind(("127.0.0.1", 0))
    for target, sock in ((echo_tcp, tcp), (echo_udp, udp)):
        threading.Thread(target=target, args=(sock,), daemon=True).start()
    with socket.create_server(("127.0.0.1", 0)) as free:
        port = free.getsockname()[1]

    # It serves from child processes, so the whole group is stopped.
    server = subprocess.Popen(
        [sys.argv[1], "--port", str(port), "--threads", "1", "--allow-loopback"],
        start_new_session=True,
    )
    try:
        with open_client(port) as ws:
            ws.recv(timeout=10)
            for stream, (kind, sock) in enumerate(((TCP, tcp), (UDP, udp)), 1):
                target = struct.pack("<BH", kind, sock.getsockname()[1]) + b"127.0.0.1"
                ws.send(struct.pack("<BI", CONNECT, stream) + target)
                packet = struct.pack("<BI", DATA, stream) + b"ping"
                ws.send(packet)
                while (reply := ws.recv(timeout=10))[1:5] != packet[1:5]:
                    pass
                assert reply == packet, reply
    finally:
        os.killpg(server.pid, signal.SIGTERM)
        server.wait()


main()
