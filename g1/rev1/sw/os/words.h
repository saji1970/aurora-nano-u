/* words.c: small tools for spoken and typed sentences. */
#ifndef WORDS_H
#define WORDS_H
#include <stddef.h>
/* A tidy copy: one space between words, no mark at the end, without "hey aurora" and "um" in front.
 * Telephone numbers said digit by digit become digits. Returns 1 if the line began with "aurora". */
int tidy(const char *in, char *out, size_t n);
int has(const char *line, const char *words);	/* does the line hold one of these words or "quoted_phrases"? */
int word_count(const char *line);
const char *skip_words(const char *line, int n);	/* the rest after n words */
int a_number(const char **p);			/* "twenty five", "12", "a few": moves *p on; -1 if there is none */
/* A length of time ("in ten minutes", "half an hour") or a time of day ("at six thirty pm"), anywhere in
 * the line. now: minutes since midnight, or -1. Returns seconds from now, 0 = none, -1 = needs the clock.
 * *from and *to: where it stands in the line. */
long time_ahead(const char *line, int now, const char **from, const char **to);
void say_duration(long s, char *out, size_t n);	/* "2 minutes" */
void say_clock(int minutes, char *out, size_t n);	/* "6:12 in the evening" */
void to_you(const char *in, char *out, size_t n);	/* "call my mother" -> "call your mother" */
int is_number(const char *w, size_t n);		/* a telephone number of three digits or more */
/* The person in "tell my brother that ...": name without "my", and where the words after it begin. */
int a_person(const char *line, char *name, size_t n, const char **rest);
int a_name(const char *line, char *name, size_t n);	/* from "my name is saji", "i'm saji", "saji" */
#endif
