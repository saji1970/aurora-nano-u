# Secure boot, and the locks that go with it

The chip starts only software that we signed. The check is part of the boot ROM, which is part of the
silicon: it cannot be changed or switched off later, and it cannot be added later either.

## What happens at power-on

1. The CPU starts in the boot ROM. The debug port is closed.
2. The ROM reads the header (512 bytes) and its signature (384 bytes) from the built-in storage, the SD
   card, or, for simulation, from RAM.
3. It checks the signature with the public key that is built into the chip, beside the ROM. If the signature is wrong,
   nothing of that source is used.
4. It loads each file named in the header and compares the file's SHA-256 with the one in the signed
   header. One changed bit in Linux, OpenSBI, the device tree or the start-up picture stops the start.
5. If the header asks for it, and only then, the ROM opens the debug port. It fixes that setting until
   the next reset and jumps to the program.

If the built-in storage fails, the SD card is tried, by the same rules. If that fails too, the chip
stops. There is no way around the check: no pin, no command, no password.

| Part | Choice | Why |
| --- | --- | --- |
| Signature | RSA, 3072 bits, exponent 65537, SHA-256, PKCS #1 v1.5; the whole decrypted block is compared | About 128 bits of security, on the United States' FIPS list that professional buyers ask for, OpenSSL makes it, and checking it is short enough for a ROM: 1.6 KB of code |
| Hash | SHA-256 in hardware (`rtl/g1r1_secure.sv`), reading RAM directly | 9 MB in about a quarter of a second; the CPU alone would need several seconds |
| Time | about 30 ms for the signature | |
| Boot ROM | 4.5 of 7.6 KB used, and 384 bytes for the key | |

## Signing

```
make BOOT_KEY=/path/to/key.pem build/boot_key.hex          # the public half, 3,072 bits
python3 scripts/mkboot.py OUT ADDR:FILE ... --key /path/to/key.pem    # --debug to open the debug port
```

Without `BOOT_KEY`, `make` creates a trial key in `build/`, which is not in the repository. That is right for
simulation, and wrong for a chip.

**Before a chip is ordered** its owner has to make the real key, on a computer that is not on the internet,
and keep at least two copies of it in different safe places:

* Whoever has the private key can sign software for every chip with this ROM.
* If it is lost, those chips can never get new software.
* It must never be put into this repository, which is public. Only the public half is needed for the ROM
  and the layout: `openssl rsa -in key.pem -pubout -out key.pub.pem`, then `BOOT_KEY=key.pub.pem`.

### The key goes into the layout last

The key is not mixed with the logic of the chip. Each of its bits is a small cell of our own that offers a one and a zero
(`rtl/g1r1_key.sv`, `layout/keybit.py`), and two tiny contacts choose. The layout is made without them, and its wires and
timing are the same for every key. `layout/key.py` puts the contacts into the finished file and reads all bits back:

```
layout/or.sh places_key.tcl 6_final OUT=/work/gc/key.places
python3 layout/key.py chip.gds key.places build/boot_key.hex chip-with-key.gds      # a few minutes
python3 layout/key.py --read chip-with-key.gds key.places                          # which key is in this file?
```

It changes one layer (Via1), so a later series with another key needs one new mask, not a new set. A file without a key,
or with the trial key, must not go to a factory.

## The debug port

The JTAG port can do anything with the CPU and memory, so it is closed at power-on and by `RST_N`. While it is
closed a debugger can read the chip's identity, and every other access is refused (`rtl/g1r1_debug.sv`). Software signed with
`--debug` opens it. It then stays open through a restart, so that the start itself can be
watched, until software without that permission starts. Such an image opens the port of *every* chip with the same key, so it must be
kept as safely as the key.

For the first 20 trial chips this has a price: if the boot ROM itself does not run on the real chip, the
debugger cannot help to find out why. The two tests below still work then. Whether the first chips should be made
with an open port is worth deciding before the order. It is one more bit beside the key (`make DEBUG_OPEN=1`), put in at the same moment, and signatures are checked either way.

The tests after manufacture ([layout.md](layout.md)) also use the JTAG pins and stay open. They are no way around the locks:
the chip holds no secrets that could be read out, and entering or leaving a test resets everything
in it, so it starts again with the boot ROM.

## What this does not protect against

* **Old versions.** A signed older system still starts. To refuse it the chip would need a counter that
  survives power-off, and IHP's open kit has no such memory. The storage chip's protected area (RPMB)
  can hold one; that is work for the update software.
* **The data partition.** Photos and settings on the storage are neither encrypted nor checked.
* **Everything after the start.** The kernel is ours, but a fault in it can still be used.
* **Someone who opens the glasses** and changes RAM contents on the wires while the chip runs, or who
  disturbs its supply or clock at the right moment. The chip has no protection against that.
* The check has been tested in simulation and has not been reviewed by a security specialist.

## Tests

`make boot-test` tries 24 cases on the simulated chip: good systems from RAM, storage and SD card, a changed
program, a changed header, another key, five kinds of bad signature, the old format without a signature, files of
awkward lengths, and RAM chips that need other delay settings. `make jtag-test` checks that a debugger gets in only with a
`--debug` signature. `make unit-test` checks the hash against published examples.
