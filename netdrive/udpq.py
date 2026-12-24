#!/usr/bin/env python3
"""udpq.py PORT HEX - send one UDP packet to 127.0.0.1:PORT, print the answer
in hex (or nothing after 1 s). For test_netdrive.js with the real server."""
import socket, sys
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.settimeout(1.0)
s.sendto(bytes.fromhex(sys.argv[2]), ('127.0.0.1', int(sys.argv[1])))
try:
    print(s.recvfrom(2048)[0].hex())
except socket.timeout:
    pass
