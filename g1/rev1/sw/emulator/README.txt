Aurora OS in the emulator
=========================

Start: double-click start.command (needs QEMU: brew install qemu).
Type in the Terminal window. The glasses' view is in the window "Aurora OS".
The command centre opens in your browser: reports and photos appear there after
a reload, and an order typed there comes back with the next report or photo.

Try:  help / status / find red / take a photo / send photo, then yes /
      report all quiet, then yes / note check the gate / notes / power off, then yes

The command centre keeps its photos in the folder "received".
Notes and photos on the glasses are kept in storage.img. Delete that file to start afresh.

What is real: the RISC-V Linux system and the Aurora OS programs, the same as on
our chip. What is not: QEMU stands in for the chip, the camera picture is drawn,
the AI engine and JPEG run as ordinary software, and the modem only pretends.
Texts are not sent to anyone; see modem.log. Nothing leaves this computer.
