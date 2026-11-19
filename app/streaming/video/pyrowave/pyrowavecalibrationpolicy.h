#pragma once

#include "pyrowavebandwidth.h"

namespace PyroWaveCalibration {
constexpr int stepKbps = 5000;

inline int roundDown(double kbps) { return int(kbps / stepKbps) * stepKbps; }
inline int roundUp(double kbps) { return int(std::ceil(kbps / stepKbps)) * stepKbps; }

struct BitrateBudget {
    int linkKbps = 0;
    pyrowave::bandwidth::transport_t transport;
    bool useWireBudget = false;

    int appliedKbps(int imageKbps, int fps) const
    {
        return useWireBudget ? roundUp(pyrowave::bandwidth::total_kbps(imageKbps, fps, transport)) : imageKbps;
    }

    int imageCapacity(int fps) const
    {
        if (!useWireBudget) return linkKbps;
        if (fps <= 0 || transport.packetsize <= 16) return 0;
        // Match Vibeshine's frame limit, reserving one block when FEC is enabled.
        const double frameBytes = (transport.critical_fec_percentage > 0 ? 3000.0 : 4000.0) *
                                  (transport.packetsize - 16) - 8;
        int image = roundDown((std::min)(pyrowave::bandwidth::image_kbps(linkKbps, fps, transport),
                                        frameBytes * fps / 125.0));
        while (image >= stepKbps && appliedKbps(image, fps) > linkKbps) image -= stepKbps;
        return image;
    }
};

template<class Cost> struct DeviceResult {
    int imageKbps;
    Cost cost;
    bool deviceLimited = false;
};

// The ceiling is the codec recommendation or a lower network limit. Lower
// it only when a full measurement passes and the floor shows meaningful savings.
template<class Measure, class Quick, class KeepsUp, class Cancelled>
auto searchDevice(int requestedKbps, int floorKbps, Measure measure, Quick quick,
                  KeepsUp keepsUp, Cancelled cancelled)
{
    auto initial = measure(requestedKbps);
    DeviceResult<decltype(initial)> result {requestedKbps, initial};
    if (!initial.ok || keepsUp(initial) || floorKbps < stepKbps || floorKbps >= requestedKbps || cancelled()) {
        return result;
    }

    const auto floorCost = quick(floorKbps);
    // A bitrate reduction needs at least a 10% improvement in measured GPU cost.
    if (!floorCost.ok || floorCost.meanMs > initial.meanMs * 0.9 || cancelled()) return result;
    const auto floor = floorCost.overloaded ? floorCost : measure(floorKbps);
    if (!keepsUp(floor) || cancelled()) return result;

    int low = floorKbps;
    int high = requestedKbps;
    result = {low, floor, true};
    for (int step = 0; step < 6 && !cancelled(); ++step) {
        const int middle = roundDown((low + high) / 2.0);
        if (middle <= low) break;
        const auto cost = measure(middle);
        if (keepsUp(cost)) {
            low = middle;
            result = {low, cost, true};
        }
        else high = middle;
    }
    return result;
}
} // namespace PyroWaveCalibration
