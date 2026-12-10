#!/usr/bin/env python3
"""A stand-in for the Discord client's local IPC socket, for testing godot/core/discord.gd.

Listens on <dir>/discord-ipc-0, answers the handshake with READY and every command with its
nonce, and logs every frame it gets (one JSON object per line) to <dir>/fake-discord.log.

Steered through a control socket, <dir>/fake-discord.ctl: send one line, get one line back.
  join CODE      send ACTIVITY_JOIN with secret CODE to the connected game
  ping           send a ping (op 3); the game should answer with a pong (op 4)
  restart SECS   drop the game, remove the socket, and come back SECS seconds later
  quit           stop

Usage: fake_discord.py <dir>
"""

import asyncio
import json
import os
import struct
import sys
import time

DIR = sys.argv[1]
SOCK = os.path.join(DIR, "discord-ipc-0")
CTL = os.path.join(DIR, "fake-discord.ctl")
LOG = os.path.join(DIR, "fake-discord.log")

clients = []  # (reader, writer) of connected games, newest last
tasks = []  # keeps restarts alive
server = None
done = asyncio.Event()


def log(entry):
    entry["t"] = round(time.time(), 3)
    with open(LOG, "a") as f:
        f.write(json.dumps(entry) + "\n")
    print("fake-discord:", json.dumps(entry), flush=True)


def frame(op, data):
    body = json.dumps(data).encode()
    return struct.pack("<II", op, len(body)) + body


async def read_frame(reader):
    head = await reader.readexactly(8)
    op, n = struct.unpack("<II", head)
    body = await reader.readexactly(n)
    try:
        data = json.loads(body.decode()) if body else None
    except ValueError:
        data = {"unparsed": body.decode(errors="replace")}
    return op, data


async def handle(reader, writer):
    conn = (reader, writer)
    clients.append(conn)
    log({"event": "connected"})
    try:
        while True:
            op, data = await read_frame(reader)
            log({"op": op, "data": data})
            if op == 0:
                writer.write(frame(1, {"cmd": "DISPATCH", "evt": "READY", "data": {"v": 1, "user": {"id": "1", "username": "fake"}}}))
            elif op == 1:
                answer = {"cmd": data.get("cmd"), "nonce": data.get("nonce"), "evt": None, "data": data.get("args", {}).get("activity") if data.get("cmd") == "SET_ACTIVITY" else {}}
                if data.get("cmd") == "SUBSCRIBE":
                    answer["data"] = {"evt": data.get("evt")}
                writer.write(frame(1, answer))
            elif op == 2:
                break
            await writer.drain()
    except (asyncio.IncompleteReadError, ConnectionError):
        pass
    finally:
        log({"event": "disconnected"})
        if conn in clients:
            clients.remove(conn)
        writer.close()


async def listen():
    global server
    if os.path.exists(SOCK):
        os.unlink(SOCK)
    server = await asyncio.start_unix_server(handle, path=SOCK)
    log({"event": "listening", "path": SOCK})


async def stop_listening():
    global server
    if server:
        server.close()
        server = None
    for _, w in list(clients):
        w.close()
    clients.clear()
    if os.path.exists(SOCK):
        os.unlink(SOCK)
    log({"event": "down"})


async def control(reader, writer):
    line = (await reader.readline()).decode().strip()
    parts = line.split()
    reply = "ok"
    log({"control": line})
    if not parts:
        reply = "empty"
    elif parts[0] == "join":
        if clients:
            msg = {"cmd": "DISPATCH", "evt": "ACTIVITY_JOIN", "data": {"secret": parts[1] if len(parts) > 1 else ""}}
            clients[-1][1].write(frame(1, msg))
            await clients[-1][1].drain()
        else:
            reply = "no game connected"
    elif parts[0] == "ping":
        if clients:
            clients[-1][1].write(frame(3, {"n": 1}))
            await clients[-1][1].drain()
        else:
            reply = "no game connected"
    elif parts[0] == "restart":
        async def restart(secs):
            await stop_listening()
            await asyncio.sleep(secs)
            await listen()

        tasks.append(asyncio.get_running_loop().create_task(restart(float(parts[1]) if len(parts) > 1 else 3)))
    elif parts[0] == "quit":
        done.set()
    else:
        reply = "unknown command"
    writer.write((reply + "\n").encode())
    await writer.drain()
    writer.close()


async def main():
    os.makedirs(DIR, exist_ok=True)
    await listen()
    if os.path.exists(CTL):
        os.unlink(CTL)
    ctl = await asyncio.start_unix_server(control, path=CTL)
    await done.wait()
    ctl.close()
    await stop_listening()


asyncio.run(main())
