#ifndef CSUPPORT_H
#define CSUPPORT_H

#include <stddef.h>
#include <sqlite3.h>
#include <zlib.h>

/// Decomprime un file gzip in memoria: restituisce un buffer da liberare con free(), o NULL.
unsigned char *mpl_gunzip(const unsigned char *src, size_t n, size_t *out_n);

/// inflateInit2 per i file di uno zip (nessuna intestazione): è una macro che Swift non importa.
int mpl_inflate_init(z_stream *z);
int mpl_deflate_init(z_stream *z);

/// SQLITE_TRANSIENT è una macro con un cast che Swift non importa.
int mpl_bind_text(sqlite3_stmt *st, int i, const char *s, int n);
int mpl_bind_blob(sqlite3_stmt *st, int i, const void *p, int n);

#endif
