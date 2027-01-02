# The language model of Aurora OS

A small language model that runs on the glasses' own processor, with no connection. It reads
what the wearer said or typed, picks one of Aurora OS's actions or the kind of small talk, and finds the message in
the sentence:

| The wearer | What the model makes of it |
| --- | --- |
| "where is my red cup" | find |
| "let hq know the water is rising" | report, "the water is rising" |
| "how are you holding up" | howare, answered by `../sw/os/talk.c` |
| "who won the world cup" | none of our actions |

It does not write text (every answer of Aurora is written by hand in `../sw/os`) and cannot answer questions about the world. A model that can (a billion
numbers and more) does not fit in the chip's 128 MB of RAM next to the rest at a usable speed.

## What it is

* A transformer with 3 layers, 425,000 numbers, trained here (`net.py`, `train.py`).
* 25,000 English words come in as ready-made word vectors ([Explosion vectors](https://github.com/explosion/spacy-models),
  CC0), so the model knows words that are not in our training sentences. Unknown words and typing
  mistakes come in letter by letter, in groups of three.
* `lang.net`, 3.7 MB, is part of the Linux image, so the signature of [secure boot](../docs/secure-boot.md) covers it.
* `../sw/os/lang.c` runs it in plain C on the CVA6, in floating point. The AI engine is not used.

Training sentences are made from written patterns (`data.py`); about a third are
crowd-written sentences from [CLINC150](https://github.com/clinc/oos-eval) (CC BY 3.0, Larson et al.,
2019), mostly as examples of what the glasses can *not* do.

## What Aurora OS does with it

* Exact commands ("find red", a single word), the buttons, and sentences that begin like a message, a note or a reminder
  ("tell my brother ...", "remember that ...", "remind me ...") are matched by their words, without the model.
* From 80 % certainty on the action runs. From 45 % on, the glasses ask "Do you mean ...?"; what only looks something up runs
  from 60 % on without asking. Below, they say that they did not understand.
* The model only picks from the list in `main.c`. Texts, reports, photos to the command centre, deleting and
  power off still need the wearer's "yes". The rescue shell is not on its list.
* If the file is missing or damaged, keywords do all of it, as before.
* The inside of the model also serves **apps**: 128 numbers that stand for the meaning of a sentence. An app brings example
  sentences, and the nearest example wins ([app-conversation.md](../docs/app-conversation.md)).

## Results, 2 January 2027

`test.tsv` has 123 sentences of five words or more, written while the last training was running and used once. They cover 41 kinds of sentence, not 15 as
before. The same author wrote the patterns and the test, and nobody else has tried it yet, so expect real wearers to do worse.
This is the model alone; the rules above repair some of it.

| 123 new sentences | |
| --- | --- |
| Right at once | 89 (72 %) |
| Right after "Do you mean ...?" | 16 |
| Unsure, leans to the wrong one | 7 |
| "I did not understand" | 10 |
| Does the wrong thing | 1 |
| Message found word for word | 20 of 20 |

With 15 kinds of sentence the model before this one had 84 % at once, on another test. Small talk made its work harder.

| Sentences of CLINC150's test part, written by other people | Right at once | Right after asking | Unsure, wrong one | Wrong | Not understood |
| --- | --- | --- | --- | --- | --- |
| 113 that fit one of our actions (texts, time, notes, help) | 85 | 12 | 7 | 0 | 9 |
| 810 of small talk | 550 (68 %) | 88 | 56 | 24 | 92 |
| 4,360 that fit neither (music, banking, travel ...) | 4,118 (94 %) | | 148 | 94 (2 %) | |

Apps (`apps.py`): 20 kinds of sentence that the model never saw play 20 apps with 10 examples each.

| CLINC150's test part | Right app at once | Right app after asking | Wrong app | Asks for the wrong one |
| --- | --- | --- | --- | --- |
| 600 sentences for these apps | 277 (46 %) | 97 (16 %) | 6 (1 %) | 28 (5 %) |
| 4,900 other sentences | | | 209 (4 %) | 503 (10 %) |

So free wording reaches an app less surely than Aurora's own actions. The wordings that the app's maker lists always work, and more examples help.

All of these are typed sentences without mistakes. For spoken ones see [speech](../speech). `../sw/os/test` holds whole conversations
(`make -C ../sw/os talk-test`): 103 of 103 answers as expected, but these are the conversations it was repaired with.

| Speed on the simulated chip (board's RAM chips at pin level, no OS) | Clocks | At 48 MHz |
| --- | --- | --- |
| "grab a shot of this", 5 words | 13.1 million | 0.27 s |
| "let headquarters know that the north gate is open and two people went inside", 14 words | 27.6 million | 0.58 s |

In Aurora OS on Linux the display and the other programs take their share of the RAM. The speeds are from 29 December; the
present model has the same layers and was not timed again. Measured on the same chip with a
somewhat slower version of `lang.c`: 0.98 s for the first sentence after start-up, 5 words (the model is not in the cache yet), then
0.66 s for 8 words and 0.40 s for 5. That version needed 0.35 s for 5 words without an OS. The present version was
not run under Linux on the simulated chip, only in the emulator.

`sw/os/lang.c` gives the same answers as PyTorch on all 6,099 test sentences (`check.py`).

## Running it

```
pip install torch numpy msgpack wordfreq
# en_core_web_md 3.8.0 from the releases of explosion/spacy-models, unpacked; data_full.json from clinc/oos-eval
python3 train.py .../en_core_web_md-3.8.0/vocab data_full.json lang.net 7000   # 10 to 20 minutes on 4 cores
python3 train.py .../vocab data_full.json lang.net 10000 lang.net.pt   # goes on from an earlier training
python3 apps.py lang.net.pt data_full.json    # how well sentences reach apps
python3 check.py lang.net data_full.json      # the C code against PyTorch; needs lang.net.pt from the training
make -C .. lang-test                          # speed on the simulated chip
```
