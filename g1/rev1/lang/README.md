# The language model of Aurora OS

A small language model that runs on the glasses' own processor, with no connection. It reads
what the wearer typed (later: said), picks one of Aurora OS's actions, and finds the message in
the sentence:

| The wearer | What the model makes of it |
| --- | --- |
| "where is my red cup" | find |
| "let hq know the water is rising" | report, "the water is rising" |
| "who won the world cup" | none of our actions |

It does not write text and cannot answer questions about the world. A model that can (a billion
numbers and more) does not fit in the chip's 128 MB of RAM next to the rest at a usable speed.

## What it is

* A transformer with 3 layers, 422,000 numbers, trained here (`net.py`, `train.py`).
* 25,000 English words come in as ready-made word vectors ([Explosion vectors](https://github.com/explosion/spacy-models),
  CC0), so the model knows words that are not in our training sentences. Unknown words and typing
  mistakes come in letter by letter, in groups of three.
* `lang.net`, 3.3 MB, is part of the Linux image, so the signature of [secure boot](../docs/secure-boot.md) covers it.
* `../sw/os/lang.c` runs it in plain C on the CVA6, in floating point. The AI engine is not used.

Training sentences are made from written patterns (`data.py`); about a third are
crowd-written sentences from [CLINC150](https://github.com/clinc/oos-eval) (CC BY 3.0, Larson et al.,
2019), mostly as examples of what the glasses can *not* do.

## What Aurora OS does with it

* Exact commands ("find red", "note ...", a single word) and the buttons are matched by keyword, without the model.
* From 80 % certainty on the action runs. From 45 % on, the glasses ask "Do you mean ...?". Below, they say that they can not help.
* The model only picks from the list in `main.c`. Texts, reports, photos to the command centre and
  power off still need the wearer's "yes". The rescue shell is not on its list.
* If the file is missing or damaged, keywords do all of it, as before.

* One rule on top of the model: "look" becomes "person" when the sentence has a word like "someone" in it.
  The picture is shown either way.

## Results, 29 December 2026

`test.tsv` has 116 sentences, written while the last training was running and used once. Nobody else has tried it yet: the same
author wrote the patterns and the test, so expect real wearers to do worse.

| 116 new sentences | |
| --- | --- |
| Right at once | 98 (84 %) |
| Right after "Do you mean ...?" | 9 |
| Asks about the wrong action | 3 |
| "I can not help with that" | 3 |
| Does the wrong thing | 3 |
| Message found word for word | 19 of 22 |

One of the three lost messages lost a word that matters: "write down three bags of cement" became "bags of cement".
Look at the display before saying yes.

| Sentences of CLINC150's test part, written by other people | Right at once | Right after asking | Wrong action asked | Wrong action done | Not understood |
| --- | --- | --- | --- | --- | --- |
| 113 that fit one of our actions (texts, time, notes, help) | 94 | 5 | 1 | 3 | 10 |
| 5,050 that do not (music, banking, travel ...) | 4,663 (92 %) | | 231 | 156 (3 %) | |

The sentences of both tables are typed text without mistakes. Speech is not tested; Aurora OS has no speech recognition yet.

| Speed on the simulated chip (board's RAM chips at pin level, no OS) | Clocks | At 48 MHz |
| --- | --- | --- |
| "grab a shot of this", 5 words | 13.1 million | 0.27 s |
| "let headquarters know that the north gate is open and two people went inside", 14 words | 27.6 million | 0.58 s |

In Aurora OS on Linux the display and the other programs take their share of the RAM. Measured on the same chip with a
somewhat slower version of `lang.c`: 0.98 s for the first sentence after start-up, 5 words (the model is not in the cache yet), then
0.66 s for 8 words and 0.40 s for 5. That version needed 0.35 s for 5 words without an OS. The present version was
not run under Linux on the simulated chip, only in the emulator.

`sw/os/lang.c` gives the same answers as PyTorch on all 5,546 test sentences (`check.py`).

## Running it

```
pip install torch numpy msgpack wordfreq
# en_core_web_md 3.8.0 from the releases of explosion/spacy-models, unpacked; data_full.json from clinc/oos-eval
python3 train.py .../en_core_web_md-3.8.0/vocab data_full.json lang.net 7000   # 10 to 20 minutes on 4 cores
python3 check.py lang.net data_full.json      # the C code against PyTorch; needs lang.net.pt from the training
make -C .. lang-test                          # speed on the simulated chip
```
