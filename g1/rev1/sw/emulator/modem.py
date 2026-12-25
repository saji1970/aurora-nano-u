#!/usr/bin/env python3
"""The modem of the emulator: answers the AT commands Aurora OS uses. It sends
nothing anywhere; texts are only written to modem.log.
Usage: modem.py PORT (QEMU connects to it)"""
import re, socket, sys, time

srv = socket.create_server(("127.0.0.1", int(sys.argv[1]))); print("modem ready", flush=True)
con, _ = srv.accept()
echo, line, sms, count = True, b"", None, 0
start = None                                             # when the radio went on

def say(*lines):
    con.sendall("".join(f"\r\n{l}\r\n" for l in lines).encode())

def at(cmd):
    global echo, sms, start
    a = cmd.upper()
    up = start is not None and time.monotonic() - start > 2
    if a[:2] != "AT": return
    a = a[2:]
    if a == "E0": echo = False
    elif a == "+CFUN=1": start = start or time.monotonic()
    elif a == "+CPIN?": say("+CPIN: READY")
    elif a == "+CSQ": say("+CSQ: 24,99" if up else "+CSQ: 99,99")
    elif a == "+C5GREG?": say(f"+C5GREG: 0,{1 if up else 2}")
    elif a == "+COPS?": say('+COPS: 0,0,"TEST NETWORK",11' if up else "+COPS: 0")
    elif a == "+CCLK?":
        z = time.localtime().tm_gmtoff // 900
        say(time.strftime('+CCLK: "%y/%m/%d,%H:%M:%S') + f'{z:+03d}"')
    elif a.startswith("+CMGS=") and up:
        sms = cmd[8:]; con.sendall(b"\r\n> "); return
    elif not (a in ("", "+CMEE=2", "+CMGF=1", "+CGACT=0,1") or a.startswith('+CGDCONT=1,"IP"') or a == "+CGACT=1,1" and up):
        return say("ERROR")
    say("OK")

while data := con.recv(256):
    for b in data:
        c = bytes([b])
        if sms is not None:
            if b in (0x1A, 0x1B):
                if b == 0x1A:
                    count += 1
                    print(time.strftime("%H:%M:%S"), "text, not really sent, to", sms, re.sub(r"[^ -~]", " ", line.decode("latin1")), flush=True)
                    say(f"+CMGS: {count}")
                say("OK"); sms, line = None, b""
            else: line += c
            continue
        if echo: con.sendall(c)
        if c == b"\r": l, line = line.decode("latin1"), b""; at(l)
        elif c != b"\n": line += c
