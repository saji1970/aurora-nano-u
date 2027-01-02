#!/bin/bash
# Starts Aurora OS in QEMU. On a Mac: double-click. Talk or type in the
# browser page that opens, or type in this window.
cd "$(dirname "$0")" || exit 1
PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
command -v qemu-system-riscv64 > /dev/null || { echo "QEMU is missing. Install it with: brew install qemu"; exit 1; }
command -v python3 > /dev/null || { echo "Python 3 is missing. Install it with: brew install python"; exit 1; }
python3 -c 'import socket; socket.create_connection(("127.0.0.1", 18475), 1)' 2> /dev/null && { echo "Aurora OS is already running: http://127.0.0.1:18475"; exit 1; }
[ -f storage.img ] || cp storage-new.img storage.img      # notes and photos stay here
trap 'kill $jobs 2> /dev/null' EXIT
C=18473                                                   # the glasses find the command centre here, see storage
M=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
python3 modem.py "$M" > modem.log 2>&1 & jobs="$!"
python3 command_centre.py --port "$C" --dir "received/$(date +%Y-%m-%d_%H.%M.%S)" --say "Unit 2 is at the north gate." > command-centre.log 2>&1 & jobs="$jobs $!"
python3 talk.py > talk.log 2>&1 & jobs="$jobs $!"
for _ in $(seq 50); do grep -q ready modem.log && grep -q http command-centre.log && grep -q http talk.log && break; sleep 0.1; done
echo "Command centre: http://127.0.0.1:$C  (open it in a browser)"
echo "Talk to Aurora: http://127.0.0.1:18475  (opens in the browser; allow the microphone)"
[ -n "$NO_BROWSER" ] || ! command -v open > /dev/null || open "http://127.0.0.1:18475"
qemu-system-riscv64 -machine virt -cpu rv64 -smp 1 -m 128M -bios fw_jump.bin -kernel Image \
  -append "console=ttyS0 quiet riscv_isa_fallback video=640x480" \
  -device bochs-display,xres=640,yres=480 \
  -device sdhci-pci -device sd-card,drive=s -drive id=s,if=none,format=raw,file=storage.img \
  -netdev user,id=n -device virtio-net-pci,netdev=n,romfile= \
  -chardev socket,id=m,host=127.0.0.1,port="$M" -device pci-serial,chardev=m \
  -serial mon:stdio -name "Aurora OS" "$@"
