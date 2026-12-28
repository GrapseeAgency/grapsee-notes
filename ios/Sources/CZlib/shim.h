#ifndef GRAPSEE_PSD_ZLIB_H
#define GRAPSEE_PSD_ZLIB_H
#include <zlib.h>

/* A PSD plane is one complete RFC1950 stream of a previously validated exact
   length. Never inflate to dynamically enlarged storage or accept a trailing
   member. One scratch byte distinguishes a finished plane from overflow. */
static inline int grapsee_psd_inflate_exact(const unsigned char *input, unsigned int input_size,
                                            unsigned char *output, unsigned int expected) {
    if (!input || !input_size || !output) return 0;
    z_stream s = {0};
    if (inflateInit(&s) != Z_OK) return 0;
    unsigned char extra;
    s.next_in = (Bytef *) input; s.avail_in = input_size;
    s.next_out = expected ? output : &extra; s.avail_out = expected ? expected : 1;
    int code = inflate(&s, Z_FINISH);
    if (code == Z_BUF_ERROR && s.avail_out == 0 && s.total_out == expected) {
        s.next_out = &extra; s.avail_out = 1; code = inflate(&s, Z_FINISH);
    }
    int ok = code == Z_STREAM_END && s.total_in == input_size && s.total_out == expected;
    inflateEnd(&s);
    return ok;
}
#endif
