/* Writes down what is said in WAV files (16 kHz, 16 bit, one channel): hear [-w WORDS] FILE...
 * WORDS: a file with one expected word or name on each line. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "../sw/os/speech.h"
int main(int n, char **v)
{
	static int16_t pcm[16000 * 60];
	char t[600];
	int e = speech_open(), i = 1;
	if (e) { fprintf(stderr, "no model: %d\n", e); return 1; }
	if (n > 2 && !strcmp(v[1], "-w")) {
		FILE *f = fopen(v[2], "r"); char *g;
		while (f && fgets(t, sizeof t, f)) { t[strcspn(t, "\n")] = 0; g = strchr(t, '\t'); if (g) *g++ = 0; if (speech_expect(t, g ? atof(g) : 1)) fprintf(stderr, "can not expect %s\n", t); }
		i = 3;
	}
	for (; i < n; i++) {
		FILE *f = fopen(v[i], "rb");
		if (!f) { perror(v[i]); return 1; }
		fseek(f, 44, SEEK_SET);
		int k = fread(pcm, 2, sizeof pcm / 2, f); fclose(f);
		clock_t c = clock();
		speech_start(); speech_feed(pcm, k); speech_end(); speech_text(t, sizeof t);
		printf("%s\t%s\t%.3f\n", v[i], t, (double)(clock() - c) / CLOCKS_PER_SEC / (k / 16000.));
	}
}
