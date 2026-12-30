/* The seed libc supports only the single-byte C locale. */
const char *locale_charset(void) { return "ASCII"; }

/* hash.c converts a float to size_t. The seed runtime supplies the
 * double-precision operation, and widening a float preserves its value. */
unsigned long long __fixunssfdi(float x) { return (double)x; }
