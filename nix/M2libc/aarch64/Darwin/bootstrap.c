/* Copyright (C) 2016 Jeremiah Orians
 * Copyright (C) 2020 deesix <deesix@tuta.io>
 * This file is part of M2-Planet.
 *
 * M2-Planet is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * M2-Planet is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with M2-Planet.  If not, see <http://www.gnu.org/licenses/>.
 */

/* Darwin arm64 stage0. Descriptors are offset by one so that zero is
 * always an invalid FILE*. The libc-core entry points use the same calling
 * convention as the bootstrap C compiler. */
enum { stdin = 1, stdout = 2, stderr = 3, };
enum { EOF = 0xFFFFFFFF, NULL = 0, };
enum { EXIT_FAILURE = 1, EXIT_SUCCESS = 0, };
enum { TRUE = 1, FALSE = 0, };

void exit(int status);
void* malloc(int size);
int fgetc(FILE* f);
void fputc(char c, FILE* f);
unsigned read(FILE* f, char* bytes, unsigned count);
unsigned write(FILE* f, char* bytes, unsigned count);
FILE* open(char* path, int flags, int mode);
int fclose(FILE* f);

FILE* fopen(char* path, char* mode)
{
	if('w' == mode[0]) return open(path, 1537, 384);
	return open(path, 0, 0);
}

int strlen(char* s)
{
	int n = 0;
	while(0 != s[n]) n = n + 1;
	return n;
}

void fputs(char* text, FILE* f)
{
	write(f, text, strlen(text));
}

/* The token reader treats a short buffer as EOF. Keep reading until
 * the buffer is full or the kernel reports end of file. */
unsigned fread(char* bytes, unsigned size, unsigned count, FILE* f)
{
	if(0 == size) return 0;
	unsigned length = size * count;
	unsigned pos = 0;
	unsigned n;
	while(pos < length)
	{
		n = read(f, bytes + pos, length - pos);
		if(0 == n) break;
		pos = pos + n;
	}
	return pos / size;
}

unsigned fwrite(char* bytes, unsigned size, unsigned count, FILE* f)
{
	if(0 == size) return 0;
	return write(f, bytes, size * count) / size;
}

void* memset(void* ptr, int value, int n)
{
	char* s = ptr;
	while(0 < n)
	{
		n = n - 1;
		s[n] = value;
	}
	return ptr;
}

/* malloc takes fresh, zero-filled memory from the private mapping. */
void* calloc(int count, int size)
{
	if((count < 0) || (size < 0)) return NULL;
	if(0 < size)
	{
		if(count > 134217728 / size) return NULL;
	}
	return malloc(count * size);
}

void free(void* ptr)
{
	return;
}
