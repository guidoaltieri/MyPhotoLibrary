#include "CSupport.h"
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

unsigned char *mpl_gunzip(const unsigned char *src, size_t n, size_t *out_n) {
    z_stream z;
    memset(&z, 0, sizeof z);
    if (inflateInit2(&z, 15 + 32) != Z_OK) return NULL;
    size_t cap = n * 4 + 1024;
    unsigned char *out = malloc(cap);
    z.next_in = (unsigned char *)src;
    z.avail_in = (unsigned int)n;
    int r = Z_OK;
    while (out && r == Z_OK) {
        if (z.total_out == cap) {
            cap *= 2;
            unsigned char *bigger = realloc(out, cap);
            if (!bigger) break;
            out = bigger;
        }
        z.next_out = out + z.total_out;
        z.avail_out = (unsigned int)(cap - z.total_out);
        r = inflate(&z, Z_NO_FLUSH);
    }
    *out_n = z.total_out;
    inflateEnd(&z);
    if (r != Z_STREAM_END) {
        free(out);
        return NULL;
    }
    return out;
}

int mpl_inflate_init(z_stream *z) { return inflateInit2(z, -15); }
int mpl_deflate_init(z_stream *z) { return deflateInit2(z, 6, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY); }

int mpl_bind_text(sqlite3_stmt *st, int i, const char *s, int n) { return sqlite3_bind_text(st, i, s, n, SQLITE_TRANSIENT); }
int mpl_bind_blob(sqlite3_stmt *st, int i, const void *p, int n) { return sqlite3_bind_blob(st, i, p, n, SQLITE_TRANSIENT); }
