Aurora OS in the emulator
=========================

Start: double-click start.command (needs QEMU: brew install qemu).
A page opens in your browser, http://127.0.0.1:18475, with what the glasses
show. Allow the microphone. Then press Talk and speak, or type.
With "Always listen" on, begin with her name: "Aurora, take a photo". For ten
seconds after an answer you can go on without the name.

It is a conversation. Some things to try:

      my name is ...                     how are you today?
      tell my brother I'm running late   (she asks for the number, and keeps it)
         no, say I'll be there at eight
         yes, send it
      take a photo and send it to the command centre
      find something red  ...  and what about blue?
      remind me in ten minutes to call home
      what did I ask you to remember?
      add milk to my shopping list       let's play a quiz
      never mind                         say that again

She knows what the glasses can do, some small talk, and what the apps can do.
She does not know the world and can not look anything up. She also mishears
and misunderstands at times. Nothing is sent, deleted or switched off without
your "yes".

The command centre is on http://127.0.0.1:18473. What you send appears there;
an order typed there comes back with the next answer. It keeps photos in "received".

Your own apps: put a folder into "apps" and press "Reload apps". How to make
one is in apps/HOW-TO.md.

Notes, contacts and photos are kept in storage.img. Delete that file to start afresh.

What is real: the RISC-V Linux system and the Aurora OS programs. Listening,
understanding and speaking run inside Aurora OS, without a connection. Your
voice goes from the browser to the emulator on this computer and no further.
What is not: QEMU stands in for the chip and is many times faster. The chip itself
can not do the listening in real time yet; see speech/README.md in the repository.
The camera picture is drawn, the AI engine, the person detector and JPEG are simple
software stand-ins, and the modem only pretends. Texts are not sent to anyone; see modem.log.
