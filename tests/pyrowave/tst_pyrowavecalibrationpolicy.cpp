#include "../../app/streaming/video/pyrowave/pyrowavecalibrationpolicy.h"
#include "../vrr/assertions.h"

#include <cstdio>
#include <cstdlib>
#include <initializer_list>
#include <vector>

namespace {
namespace Bandwidth = pyrowave::bandwidth;
namespace Calibration = PyroWaveCalibration;

void testBitrateBudget()
{
    // Budget inversion for different packet sizes, FEC policies and FPS.
    for (int packet : {256, 1024, 1392}) {
        for (int fec : {0, 20, 50, 100}) {
            for (int fps : {30, 60, 120, 240}) {
                const Bandwidth::transport_t transport {packet, fec, 2, 0};
                for (int image : {5000, 100000, 765000, 2000000}) {
                    const double wire = Bandwidth::total_kbps(image, fps, transport);
                    assert(wire > image);
                    assert(Bandwidth::image_kbps(wire + 0.001, fps, transport) >= image - 1);
                }
                for (int wire : {5000, 500000, 950000, 3000000}) {
                    const Calibration::BitrateBudget budget {wire, transport, true};
                    const int image = budget.imageCapacity(fps);
                    assert(image % Calibration::stepKbps == 0);
                    assert(budget.appliedKbps(image, fps) <= wire);
                    assert(image * 125.0 / fps <= (fec ? 3000 : 4000) * (packet - 16) - 8);
                }
            }
        }
    }
    const Calibration::BitrateBudget legacy {765000, {}, false};
    assert(legacy.imageCapacity(120) == 765000);
    assert(legacy.appliedKbps(500000, 120) == 500000);
    const Calibration::BitrateBudget wire {765000, {}, true};
    assert(wire.imageCapacity(120) < 700000);
    assert(wire.appliedKbps(765000, 120) > 850000);
    assert(wire.imageCapacity(0) == 0);
    assert((Calibration::BitrateBudget {5000, {}, true}.imageCapacity(120) == 0));
}

void testDeviceSearch()
{
    struct Cost { bool ok; double meanMs; double frameMs; bool overloaded; };
    std::vector<int> full, quick;
    const auto keepsUp = [](const Cost& c) { return c.ok && !c.overloaded && c.frameMs <= 8; };
    const auto device = [&](int requested, int floor, double fixed, double variable) {
        full.clear();
        quick.clear();
        const auto cost = [&](int rate) {
            const double mean = fixed + variable * rate / 1000000;
            return Cost {true, mean, mean * 1.1, mean >= 8};
        };
        return Calibration::searchDevice(requested, floor,
            [&](int rate) { full.push_back(rate); return cost(rate); },
            [&](int rate) { quick.push_back(rate); return cost(rate); },
            keepsUp, [] { return false; });
    };

    for (int rate : {380000, 765000, 1500000, 2500000}) {
        const auto selected = device(rate, 100000, 2, 0);
        assert(selected.imageKbps == rate && keepsUp(selected.cost));
        assert(!selected.deviceLimited && full.size() == 1 && quick.empty());
    }
    // Fixed overload and slow tails without an effective saving keep the requested rate.
    auto selected = device(2500000, 100000, 8.5, 0);
    assert(selected.imageKbps == 2500000 && !keepsUp(selected.cost));
    assert(!selected.deviceLimited && full.size() == 1 && quick.size() == 1);
    selected = device(765000, 100000, 7.5, 0);
    assert(!selected.deviceLimited && !keepsUp(selected.cost));

    // Six bisections refine a bitrate-sensitive device's passing boundary.
    selected = device(2500000, 100000, 2, 4);
    const int boundary = Calibration::roundDown((8 / 1.1 - 2) / 4 * 1000000);
    assert(keepsUp(selected.cost) && selected.deviceLimited);
    assert(selected.imageKbps <= boundary && boundary - selected.imageKbps <= 40000);
    assert(full.size() <= 8);
    assert(std::find(full.begin(), full.end(), selected.imageKbps) != full.end());
    selected = device(765000, 100000, 2, 10);
    assert(keepsUp(selected.cost) && selected.deviceLimited && selected.imageKbps < 765000);
    assert(quick.size() == 1 && full.size() <= 8);
    selected = device(100000, 100000, 9, 0);
    assert(!selected.deviceLimited && quick.empty());

    const auto unusedQuickProbe = [](int) { std::abort(); return Cost {}; };
    const auto invalid = Calibration::searchDevice(765000, 100000,
        [](int) { return Cost {false, 0, 0, false}; }, unusedQuickProbe, keepsUp, [] { return false; });
    assert(!invalid.cost.ok);
    const auto cancelled = Calibration::searchDevice(765000, 100000,
        [](int) { return Cost {true, 9, 10, true}; }, unusedQuickProbe, keepsUp, [] { return true; });
    assert(!keepsUp(cancelled.cost));
}
} // namespace

int main()
{
    testBitrateBudget();
    testDeviceSearch();
    std::puts("PyroWave FEC budgets and device search tests passed");
}
