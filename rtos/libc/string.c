/*
string.h's functions, byte at a time: small, and fast enough for the
kernel's copies (queue items, TCB set-up). GCC also calls memcpy and
memset itself, for struct copies and clears.
*/
#include <string.h>

void *memcpy(void *dst, const void *src, size_t n) {

	unsigned char *d = dst;
	const unsigned char *s = src;

	while (n--)
		*d++ = *s++;

	return dst;

}

void *memset(void *dst, int c, size_t n) {

	unsigned char *d = dst;

	while (n--)
		*d++ = (unsigned char)c;

	return dst;

}

int memcmp(const void *a, const void *b, size_t n) {

	const unsigned char *p = a, *q = b;

	for (; n; n--, p++, q++) {

		if (*p != *q) {
			return *p - *q;
		}

	}

	return 0;

}

size_t strlen(const char *s) {

	const char *p = s;

	while (*p)
		p++;

	return (size_t)(p - s);

}
