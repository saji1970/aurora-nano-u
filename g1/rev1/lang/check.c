/* Reads sentences from stdin and prints what sw/os/lang.c makes of them. For check.py. */
#include <stdio.h>
#include <string.h>
#include "../sw/os/lang.h"
int main(void)
{
	char l[512]; struct lang r;
	int e = lang_open();
	if (e) { fprintf(stderr, "no model: %d\n", e); return 1; }
	while (fgets(l, sizeof l, stdin)) {
		l[strcspn(l, "\n")] = 0;
		lang_read(l, &r);
		printf("%s\t%.4f\t%.*s\n", r.intent, r.sure, r.from ? (int)(r.to - r.from) : 0, r.from ? r.from : "");
	}
}
