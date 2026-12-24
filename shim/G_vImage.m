// CGF 0x67a0834 supplies the same float kernel on both axes, zero ROI
// offsets and flags 20. Use two 16.x vImage passes. Do not modify the
// source or narrow the intermediate result to eight bits.
@import Accelerate;
#include <stdint.h>
#include <stdlib.h>
#include <math.h>

vImage_Error g16_sep(const vImage_Buffer *, const vImage_Buffer *, void *,
                     vImagePixelCount, vImagePixelCount, const float *, uint32_t,
                     const float *, uint32_t, const Pixel_8888, vImage_Flags)
    __asm__("_vImageSepConvolve_ARGB8888");
vImage_Error g16_sep(const vImage_Buffer *src, const vImage_Buffer *dst, void *temp,
                     vImagePixelCount x, vImagePixelCount y, const float *horizontal,
                     uint32_t width, const float *vertical, uint32_t height,
                     const Pixel_8888 background, vImage_Flags flags) {
    (void)temp;
    if (!src || !dst || !horizontal || !vertical) return kvImageNullPointerArgument;
    if (x || y || src->width != dst->width || src->height != dst->height)
        return kvImageInvalidParameter;
    if (flags & kvImageGetTempBufferSize) return 0;
    if (!src->data || !dst->data) return kvImageNullPointerArgument;
    if (!(width & 1) || !(height & 1)) return kvImageInvalidKernelSize;
    if (!src->width || !src->height || src->width > SIZE_MAX / 16 ||
        src->height > SIZE_MAX / (16 * src->width) ||
        src->rowBytes < src->width * 4 || dst->rowBytes < dst->width * 4)
        return kvImageInvalidParameter;
    const size_t stride = src->width * 4;
    const size_t bytes = stride * sizeof(float);
    vImage_Buffer a = {malloc(src->height * bytes), src->height, src->width, bytes};
    vImage_Buffer b = {malloc(src->height * bytes), src->height, src->width, bytes};
    vImage_Error err = kvImageMemoryAllocationError;
    if (!a.data || !b.data) goto done;
    Pixel_FFFF bg = {0, 0, 0, 0};
    if (background && (flags & kvImageBackgroundColorFill))
        for (size_t c = 0; c < 4; ++c) bg[c] = background[c];
    for (size_t j = 0; j < src->height; ++j) {
        const uint8_t *row = (const uint8_t *)src->data + j * src->rowBytes;
        float *out = (float *)a.data + j * stride;
        for (size_t i = 0; i < stride; ++i) out[i] = row[i];
    }
    err = vImageConvolve_ARGBFFFF(&a, &b, NULL, 0, 0, horizontal, 1, width, bg, flags);
    if (!err) err = vImageConvolve_ARGBFFFF(&b, &a, NULL, 0, 0, vertical, height, 1, bg, flags);
    if (!err) {
        for (size_t j = 0; j < dst->height; ++j) {
            uint8_t *row = (uint8_t *)dst->data + j * dst->rowBytes;
            const float *in = (const float *)a.data + j * stride;
            for (size_t i = 0; i < stride; ++i)
                row[i] = (uint8_t)lrintf(fminf(255, fmaxf(0, in[i])));
        }
    }
done:
    free(a.data);
    free(b.data);
    return err;
}

#if TARGET_OS_SIMULATOR
int32_t cc_round_convolution(void) {
    uint8_t src[256], dst[256] = {0};
    float input[256], tmp[256], ref[256];
    // Unequal horizontal and vertical kernels catch swapped passes.
    const float x[] = {0.25f, 0.5f, 0.25f};
    const float y[] = {0.0625f, 0.25f, 0.375f, 0.25f, 0.0625f};
    for (unsigned i = 0; i < 256; ++i) input[i] = src[i] = (uint8_t)(31*i + (i/32)*13);
    vImage_Buffer s = {src,8,8,32}, d = {dst,8,8,32};
    vImage_Buffer a = {input,8,8,128}, b = {tmp,8,8,128}, c = {ref,8,8,128};
    Pixel_FFFF bg = {0};
    if (vImageConvolve_ARGBFFFF(&a,&b,NULL,0,0,x,1,3,bg,kvImageEdgeExtend)) return -1;
    if (vImageConvolve_ARGBFFFF(&b,&c,NULL,0,0,y,5,1,bg,kvImageEdgeExtend)) return -2;
    if (g16_sep(&s,&d,NULL,0,0,x,3,y,5,NULL,kvImageEdgeExtend)) return -3;
    int32_t differences = 0;
    for (unsigned i = 0; i < 256; ++i)
        if (lrintf(ref[i]) != dst[i]) differences++;
    return differences;
}
#endif
