/* Local VP8/WebM bridge. libvpx is separately licensed; see LICENSE.libvpx/PATENTS.libvpx. */
#ifndef GRAPSEE_WEBM_H
#define GRAPSEE_WEBM_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct GrapseeWebM GrapseeWebM;
GrapseeWebM *grapsee_webm_open(const char *path, int width, int height, int fps, int bitrate_kbps, int duration_ms, uint32_t matte_rgb, char *error, size_t error_capacity);
/* ARGB straight RGBA channels packed as 0xAARRGGBB in native uint32 values. One contiguous exact-time sample. */
int grapsee_webm_frame(GrapseeWebM *encoder, const uint32_t *argb, size_t pixel_count, int pts_ms, int duration_ms);
int grapsee_webm_finish(GrapseeWebM *encoder);
const char *grapsee_webm_error(const GrapseeWebM *encoder);
void grapsee_webm_close(GrapseeWebM *encoder);
#ifdef __cplusplus
}
#endif
#endif
