/* pcodec_mex.c - pcodec (pco) codec for zarr-matlab.
 *
 *   out = pcodec_mex('compress',   nums, dtype, level, maxPageN)
 *   out = pcodec_mex('decompress', uint8vec, dtype, n)
 *
 * dtype is a pco type code (PCO_TYPE_* in cpcodec.h). nums must be a real
 * numeric array whose element size matches dtype; float16 values are passed
 * as their uint16 bit patterns. maxPageN = 0 selects pco's default paging.
 * decompress returns an n-by-1 column of the class matching dtype (uint16
 * for float16) and errors unless the chunk holds exactly n numbers.
 *
 * Links against the static cpcodec library built from pcodec's pco_c crate.
 */
#include <stdint.h>
#include <string.h>
#include <cpcodec.h>
#include "mex.h"

static size_t dtype_size(unsigned char dtype)
{
    switch (dtype) {
    case PCO_TYPE_U8: case PCO_TYPE_I8: return 1;
    case PCO_TYPE_U16: case PCO_TYPE_I16: case PCO_TYPE_F16: return 2;
    case PCO_TYPE_U32: case PCO_TYPE_I32: case PCO_TYPE_F32: return 4;
    case PCO_TYPE_U64: case PCO_TYPE_I64: case PCO_TYPE_F64: return 8;
    default: return 0;
    }
}

static mxClassID dtype_class(unsigned char dtype)
{
    switch (dtype) {
    case PCO_TYPE_U8:  return mxUINT8_CLASS;
    case PCO_TYPE_I8:  return mxINT8_CLASS;
    case PCO_TYPE_U16: return mxUINT16_CLASS;
    case PCO_TYPE_I16: return mxINT16_CLASS;
    case PCO_TYPE_F16: return mxUINT16_CLASS;
    case PCO_TYPE_U32: return mxUINT32_CLASS;
    case PCO_TYPE_I32: return mxINT32_CLASS;
    case PCO_TYPE_F32: return mxSINGLE_CLASS;
    case PCO_TYPE_U64: return mxUINT64_CLASS;
    case PCO_TYPE_I64: return mxINT64_CLASS;
    case PCO_TYPE_F64: return mxDOUBLE_CLASS;
    default: return mxUNKNOWN_CLASS;
    }
}

static unsigned char get_dtype(const mxArray *a)
{
    unsigned char dtype = (unsigned char)mxGetScalar(a);
    if (dtype_size(dtype) == 0)
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec: unknown dtype code %u", dtype);
    return dtype;
}

static void do_compress(int nrhs, const mxArray *prhs[], mxArray *plhs[])
{
    if (nrhs < 5)
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec: compress needs nums, dtype, level, maxPageN");
    const mxArray *nums = prhs[1];
    unsigned char dtype = get_dtype(prhs[2]);
    if (!mxIsNumeric(nums) || mxIsComplex(nums) || mxIsSparse(nums) ||
        mxGetClassID(nums) != dtype_class(dtype))
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec: input class does not match dtype code %u", dtype);
    size_t n = mxGetNumberOfElements(nums);

    PcoChunkConfig cfg;
    cfg.compression_level = (unsigned int)mxGetScalar(prhs[3]);
    cfg.max_page_n = (size_t)mxGetScalar(prhs[4]);

    /* pco's size guarantee assumes the default paging; each extra page adds
     * at most one chunk's metadata, which the guarantee for one number
     * bounds from above. */
    size_t bound = pco_standalone_guarantee_file_size(n, dtype);
    size_t perPage = pco_standalone_guarantee_file_size(1, dtype);
    if (bound == 0 || perPage == 0)
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec: cannot size output for %zu numbers", n);
    if (cfg.max_page_n > 0)
        bound += (n / cfg.max_page_n + 1) * perPage;

    uint8_t *tmp = (uint8_t *)mxMalloc(bound);
    size_t written = 0;
    PcoError err = pco_standalone_simple_compress_into(
        mxGetData(nums), n, dtype, &cfg, tmp, bound, &written);
    if (err != PcoSuccess) {
        mxFree(tmp);
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec: compression failed (error %d)", (int)err);
    }
    plhs[0] = mxCreateNumericMatrix(1, (mwSize)written, mxUINT8_CLASS, mxREAL);
    memcpy(mxGetData(plhs[0]), tmp, written);
    mxFree(tmp);
}

static void do_decompress(int nrhs, const mxArray *prhs[], mxArray *plhs[])
{
    if (nrhs < 4)
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec: decompress needs bytes, dtype, n");
    if (mxGetClassID(prhs[1]) != mxUINT8_CLASS)
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec: compressed input must be uint8");
    const uint8_t *in = (const uint8_t *)mxGetData(prhs[1]);
    size_t inLen = mxGetNumberOfElements(prhs[1]);
    unsigned char dtype = get_dtype(prhs[2]);
    size_t n = (size_t)mxGetScalar(prhs[3]);

    plhs[0] = mxCreateNumericMatrix((mwSize)n, 1, dtype_class(dtype), mxREAL);
    size_t written = 0;
    PcoError err = pco_standalone_simple_decompress_into(
        in, inLen, dtype, mxGetData(plhs[0]), n, &written);
    if (err != PcoSuccess)
        mexErrMsgIdAndTxt("zarr:CodecError",
                          "pcodec: decompression failed (corrupt chunk or dtype mismatch)");
    if (written != n)
        mexErrMsgIdAndTxt("zarr:CodecError",
                          "pcodec: chunk holds %zu numbers; expected %zu", written, n);
}

void mexFunction(int nlhs, mxArray *plhs[], int nrhs, const mxArray *prhs[])
{
    (void)nlhs;
    if (nrhs < 1 || !mxIsChar(prhs[0]))
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec_mex: first argument must be 'compress' or 'decompress'");
    char op[16];
    mxGetString(prhs[0], op, sizeof(op));
    if (strcmp(op, "compress") == 0)
        do_compress(nrhs, prhs, plhs);
    else if (strcmp(op, "decompress") == 0)
        do_decompress(nrhs, prhs, plhs);
    else
        mexErrMsgIdAndTxt("zarr:CodecError", "pcodec_mex: unknown op '%s'", op);
}
