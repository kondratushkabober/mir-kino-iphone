#include <string.h>
#include <zlib.h>

int mk_inflate_raw(const unsigned char *src, unsigned long src_len,
                   unsigned char *dst, unsigned long *dst_len) {
    z_stream strm;
    int ret;
    if (!src || !dst || !dst_len || src_len > 0xFFFFFFFFu || *dst_len > 0xFFFFFFFFu) {
        return -1;
    }
    memset(&strm, 0, sizeof(strm));
    if (inflateInit2(&strm, -15) != Z_OK) {
        return -1;
    }
    strm.next_in = (Bytef *)src;
    strm.avail_in = (uInt)src_len;
    strm.next_out = dst;
    strm.avail_out = (uInt)(*dst_len);
    ret = inflate(&strm, Z_FINISH);
    *dst_len = strm.total_out;
    inflateEnd(&strm);
    return ret == Z_STREAM_END ? 0 : -1;
}
