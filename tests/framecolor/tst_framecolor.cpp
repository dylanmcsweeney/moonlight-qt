#include "../vrr/assertions.h"
#include "../../app/streaming/video/framecolor.h"

#include <cstdio>

int main()
{
    AVFrame frame {};
    frame.color_range = AVCOL_RANGE_UNSPECIFIED;
    frame.colorspace = AVCOL_SPC_UNSPECIFIED;
    frame.color_primaries = AVCOL_PRI_UNSPECIFIED;
    frame.color_trc = AVCOL_TRC_UNSPECIFIED;

    auto full = frame;
    completeFrameColorMetadata(full, COLOR_RANGE_FULL, COLORSPACE_REC_709, false);
    assert(full.color_range == AVCOL_RANGE_JPEG);
    assert(full.colorspace == AVCOL_SPC_BT709 && full.color_primaries == AVCOL_PRI_BT709);
    assert(full.color_trc == AVCOL_TRC_BT709);

    auto limited = frame;
    completeFrameColorMetadata(limited, COLOR_RANGE_LIMITED, COLORSPACE_REC_601, false);
    assert(limited.color_range == AVCOL_RANGE_MPEG);
    assert(limited.colorspace == AVCOL_SPC_SMPTE170M);
    assert(limited.color_primaries == AVCOL_PRI_SMPTE170M && limited.color_trc == AVCOL_TRC_SMPTE170M);

    auto hdr = frame;
    completeFrameColorMetadata(hdr, COLOR_RANGE_LIMITED, COLORSPACE_REC_709, true);
    assert(hdr.color_range == AVCOL_RANGE_MPEG);
    assert(hdr.colorspace == AVCOL_SPC_BT2020_NCL && hdr.color_primaries == AVCOL_PRI_BT2020);
    assert(hdr.color_trc == AVCOL_TRC_SMPTE2084);

    auto explicitMetadata = frame;
    explicitMetadata.color_range = AVCOL_RANGE_MPEG;
    explicitMetadata.colorspace = AVCOL_SPC_BT2020_CL;
    explicitMetadata.color_primaries = AVCOL_PRI_SMPTE432;
    explicitMetadata.color_trc = AVCOL_TRC_ARIB_STD_B67;
    completeFrameColorMetadata(explicitMetadata, COLOR_RANGE_FULL, COLORSPACE_REC_601, true);
    assert(explicitMetadata.color_range == AVCOL_RANGE_MPEG);
    assert(explicitMetadata.colorspace == AVCOL_SPC_BT2020_CL);
    assert(explicitMetadata.color_primaries == AVCOL_PRI_SMPTE432);
    assert(explicitMetadata.color_trc == AVCOL_TRC_ARIB_STD_B67);

    completeFrameColorMetadata(frame, -1, -1, false);
    assert(frame.color_range == AVCOL_RANGE_UNSPECIFIED && frame.colorspace == AVCOL_SPC_UNSPECIFIED);
    assert(frame.color_primaries == AVCOL_PRI_UNSPECIFIED && frame.color_trc == AVCOL_TRC_UNSPECIFIED);
    std::puts("Frame color metadata checks passed");
}
