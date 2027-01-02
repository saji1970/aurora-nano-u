# Listening: speech recognition in Aurora OS

Turns what the wearer says into words, on the processor of the glasses, without a connection.

* **The model** is the streaming Zipformer transducer "kws-zipformer-gigaspeech-3.3M" by the
  [k2-fsa project](https://github.com/k2-fsa/sherpa-onnx) (Apache 2.0, in `LICENSE-speech.net.txt`; we changed the format), trained by them on 10,000 hours of English. It has 3.3 million numbers.
  `convert.py` cuts it down to a list of 781 plain steps with 8-bit weights: `speech.net`, 4.0 MB.
* **Our code** is `../sw/os/speech.c`, plain C without libraries: the sound spectrum, the network, and the
  search for the likeliest words. It packs three 8-bit products into one 64-bit multiplication.
* **Likely wording** is `speech.lm`, 1.6 MB, made by `wording.py` from the sentences our language model learns
  from. It decides between "flip a coin" and "who have a corn".
* Names of contacts and apps get a push while the glasses run (`speech_expect()`).

The voice is [Flite](https://github.com/festvox/flite) of Carnegie Mellon University, "slt" (free licence, in its file COPYING).

## Results, 2 January 2027

All measured with computer voices (about 900 different ones, from the Piper project), with a little noise. **No real wearer has been
heard yet, and no street noise or wind**, so expect worse.

| 156 new sentences, used once | Words wrong | Sentences without a mistake |
| --- | --- | --- |
| With `speech.lm` | 7.6 % | 113 |
| Without | 14.5 % | 77 |

* On two recordings of real speech from LibriSpeech our C code gives the same words as the makers' program.
* Names and telephone numbers are the weak spot. Aurora reads a new number back digit by digit, and nothing is sent without a "yes".
* The computer that ran the test needs 0.08 s for one second of speech.
* In a spoken conversation the words were there 0.5 to 0.8 s after the end of the sentence; most of that is waiting to be sure that it has ended.

## On the chip

**The chip can not do this in real time yet.** The network needs 215 million products for each second of sound.
Even at three products in four instructions that is about 290 million instructions, and the CVA6 has 48 million clocks.
What is missing, all of it software:

1. A driver for the microphone and the speaker. The audio block is on the chip.
2. The network's large products on the AI engine (NPU2): 72 products per clock on paper, so 215 million would be
   about 6 % of its time. Not tried.
3. A lighter voice. "slt" needs more time than the chip has; Flite's older "kal16" needs about a tenth of it.

Working memory is 1.6 MB, which fits. Until then, Aurora OS on the chip is typed, and voice is in the emulator.

## Running it

```
pip install onnx onnxruntime onnxsim sentencepiece numpy
# sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01.tar.bz2 from the release "kws-models" of k2-fsa/sherpa-onnx
python3 convert.py .../sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01 speech.net
python3 wording.py .../sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01 data_full.json speech.lm 150000
gcc -O2 -fno-math-errno -DSPEECH_NET='"speech.net"' -DSPEECH_LM='"speech.lm"' -o hear hear.c ../sw/os/speech.c -lm
./hear recording.wav          # 16 kHz, 16 bit, one channel
```
