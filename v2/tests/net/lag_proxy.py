#!/usr/bin/env python3
"""A UDP relay that makes a local connection behave like the internet.

Joiners connect to --listen instead of the game port; every packet is held
back by --delay ms (each way) plus up to --jitter ms, and --loss of them are
dropped. --blackout=START:SECONDS drops everything for a while (a pulled
cable). Example:

    python3 tests/net/lag_proxy.py --listen 24611 --delay 50 --jitter 20 --loss 0.02
    godot res://main.tscn -- --join=127.0.0.1:24611
"""
import argparse, asyncio, random, time

ap = argparse.ArgumentParser()
ap.add_argument("--listen", type=int, default=24611)
ap.add_argument("--target", default="127.0.0.1:24601")
ap.add_argument("--delay", type=float, default=50.0)
ap.add_argument("--jitter", type=float, default=15.0)
ap.add_argument("--loss", type=float, default=0.01)
ap.add_argument("--blackout", default="")
ap.add_argument("--seed", type=int, default=1)
args = ap.parse_args()
random.seed(args.seed)
th, tp = args.target.split(":")
TARGET = (th, int(tp))
T0 = time.time()
bo = None
if args.blackout:
    a, b = args.blackout.split(":")
    bo = (float(a), float(a) + float(b))


def dropped() -> bool:
    t = time.time() - T0
    if bo and bo[0] <= t < bo[1]:
        return True
    return random.random() < args.loss


def later(send, data, addr):
    d = (args.delay + random.uniform(0, args.jitter)) / 1000.0
    asyncio.get_running_loop().call_later(d, send, data, addr)


class Up(asyncio.DatagramProtocol):
    """One socket toward the game per joiner."""
    def __init__(self, front, client):
        self.front, self.client = front, client

    def connection_made(self, tr):
        self.tr = tr

    def datagram_received(self, data, addr):
        if not dropped():
            later(self.front.tr.sendto, data, self.client)


class Front(asyncio.DatagramProtocol):
    def __init__(self):
        self.ups = {}

    def connection_made(self, tr):
        self.tr = tr

    def datagram_received(self, data, addr):
        asyncio.ensure_future(self.forward(data, addr))

    async def forward(self, data, addr):
        if addr not in self.ups:
            self.ups[addr] = None
            tr, _ = await asyncio.get_running_loop().create_datagram_endpoint(lambda: Up(self, addr), remote_addr=TARGET)
            self.ups[addr] = tr
        while self.ups[addr] is None:
            await asyncio.sleep(0.001)
        if not dropped():
            later(self.ups[addr].sendto, data, None)


async def main():
    await asyncio.get_running_loop().create_datagram_endpoint(Front, local_addr=("0.0.0.0", args.listen))
    print(f"lag proxy :{args.listen} -> {args.target}  delay {args.delay}+{args.jitter} ms  loss {args.loss}", flush=True)
    await asyncio.sleep(10 ** 9)

asyncio.run(main())
