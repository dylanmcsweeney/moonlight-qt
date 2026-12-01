#include "assertions.h"
#include "overlaymanager.h"
#include "../../app/streaming/video/clientpacingwarning.h"
#include "../../app/streaming/video/pyrowave/pyrowavepacketlosswarning.h"
#include <QCoreApplication>
#include <QDir>
#include <cassert>
#include <future>
#include <iostream>
#include <vector>

using namespace Overlay;
using namespace std::chrono_literals;

class Presenter : public IOverlayRenderer {
public:
    explicit Presenter(OverlayManager& manager) : manager(manager) {}
    void notifyOverlayUpdated(OverlayType type) override {
        assert(std::this_thread::get_id() != producer);
        SDL_Surface* surface = manager.getUpdatedOverlaySurface(type);
        const auto text = manager.getOverlayText(type);
        const bool enabled = manager.isOverlayEnabled(type);
        const bool hasSurface = surface != nullptr;
        SDL_FreeSurface(surface);
        std::unique_lock<std::mutex> guard(lock);
        if (type == OverlayDebug) {
            last = text;
            lastHadSurface = hasSurface;
        }
        else if (type == OverlayStatusUpdate) {
            ++statusCalls;
        }
        ++calls;
        if (type == OverlayDebug && enabled && block) {
            entered = true;
            ready.notify_all();
            ready.wait(guard, [&] { return !block; });
        }
        ready.notify_all();
    }
    void awaitText(const std::string& text) {
        std::unique_lock<std::mutex> guard(lock);
        assert(ready.wait_for(guard, 3s, [&] { return last == text; }));
    }
    OverlayManager& manager;
    const std::thread::id producer = std::this_thread::get_id();
    std::mutex lock;
    std::condition_variable ready;
    bool block = false, entered = false;
    bool lastHadSurface = false;
    unsigned calls = 0;
    unsigned statusCalls = 0;
    std::string last;
};

namespace Overlay {
struct OverlayManagerTestAccess {
    static void updateHiddenAfterHideConsumed(OverlayManager& manager) {
        // Stall dispatch after the worker consumes the hide.
        std::unique_lock<std::mutex> dispatch(manager.m_RendererLock);
        manager.setOverlayState(OverlayDebug, false);
        const auto deadline = std::chrono::steady_clock::now() + 3s;
        for (;;) {
            {
                std::lock_guard<std::mutex> state(manager.m_StateLock);
                if (!manager.m_Overlays[OverlayDebug].dirty) break;
            }
            assert(std::chrono::steady_clock::now() < deadline);
            std::this_thread::yield();
        }
        manager.updateOverlayText(OverlayDebug, "hidden after consumed hide");
    }
};
}

static void testHiddenUpdatePreservesConsumedHide()
{
    OverlayManager manager;
    Presenter presenter(manager);
    manager.setOverlayRenderer(&presenter);
    manager.updateOverlayText(OverlayDebug, "visible before hide");
    manager.setOverlayState(OverlayDebug, true);
    presenter.awaitText("visible before hide");
    {
        std::unique_lock<std::mutex> guard(presenter.lock);
        assert(presenter.ready.wait_for(guard, 3s, [&] { return presenter.statusCalls > 0; }));
        assert(presenter.lastHadSurface);
    }
    OverlayManagerTestAccess::updateHiddenAfterHideConsumed(manager);
    presenter.awaitText("hidden after consumed hide");
    {
        std::lock_guard<std::mutex> guard(presenter.lock);
        assert(!presenter.lastHadSurface);
    }
    assert(!manager.isOverlayEnabled(OverlayDebug));
    manager.setOverlayRenderer(nullptr);
}

int main(int argc, char** argv)
{
    {
        PyroWavePacketLossWarning warning;
        uint64_t now = 1000000;
        // At 100 FPS and 100 packets per frame, each window has 30,000 packets.
        const auto window = [&](unsigned lossPercent) {
            bool visible = false;
            for (unsigned frame = 0; frame < 300; ++frame, now += 10000) {
                visible = warning.observe(now, true, 100, lossPercent);
            }
            return visible;
        };
        assert(!window(1));
        assert(!window(15));
        assert(!window(15)); // Two complete moderate-loss windows are required.
        assert(window(10));
        assert(window(5)); // The alert stays visible through the hysteresis band.
        assert(!window(0)); // A complete recovery window clears the alert.
        assert(!window(30));
        assert(window(0)); // One complete high-loss window is sufficient.
        assert(!window(0));
        assert(!window(100));
        assert(window(100));
        assert(!warning.observe(now, false, 100, 100));
        assert(!window(100));
        assert(window(100));
        now += 3000000;
        assert(!warning.observe(now, true, 100, 100)); // Restart after a reporting gap.
        assert(!window(100));
        assert(warning.observe(now, true, 100, 100));
        assert(!warning.observe(now - 1, true, 100, 100)); // Restart after a clock reversal.
    }
    {
        PyroWavePacketLossWarning warning;
        uint64_t now = 1000000;
        // A hole in every frame can still be just 0.1% packet loss.
        for (unsigned frame = 0; frame < 1200; ++frame, now += 10000)
            assert(!warning.observe(now, true, 1000, 1));
        // A third of frames can lose most of their packets without accounting
        // for a significant share of the window's data packets.
        for (unsigned frame = 0; frame < 1200; ++frame, now += 10000)
            assert(!warning.observe(now, true, frame % 3 ? 1000 : 2, frame % 3 ? 0 : 1));
        // A few large lossy frames can dominate the window's packet count.
        warning = {};
        for (unsigned frame = 0; frame < 300; ++frame, now += 10000)
            assert(!warning.observe(now, true, frame % 10 ? 1 : 1000, frame % 10 ? 0 : 300));
        assert(!warning.observe(now, true, 1, 0)); // 9000 / 30270 = 29.73%.
        warning = {};
        for (unsigned frame = 0; frame < 300; ++frame, now += 10000)
            assert(!warning.observe(now, true, frame % 10 ? 1 : 1000, frame % 10 ? 0 : 310));
        assert(warning.observe(now, true, 1, 0)); // 9300 / 30270 = 30.72%.
        assert(warning.observe(now, true, 1, 0)); // Samples can share a timestamp.
        assert(warning.observe(now + 10000, true, 0, 0)); // No invented recovery sample.
    }
    {
        using Reason = ClientPacingWarning::Reason;
        ClientPacingWarning warning;
        for (uint64_t t = 1; t <= 6; ++t)
            assert(warning.observe(t * 1000000, true, true, true, false, false, 98.0) == Reason::None);
        assert(warning.observe(7000000, true, true, true, false, true, 98.0) == Reason::None);
        assert(warning.observe(8000000, true, true, true, false, true, 98.0) == Reason::None);
        assert(warning.observe(9000000, true, true, true, false, true, 98.0) == Reason::BufferLimit);
        for (uint64_t t = 10; t <= 14; ++t)
            assert(warning.observe(t * 1000000, true, true, true, false, false, 98.0) == Reason::BufferLimit);
        assert(warning.observe(15000000, true, true, false, false, false, 98.0) == Reason::None);
        for (uint64_t t = 16; t <= 20; ++t)
            assert(warning.observe(t * 1000000, true, true, true, false, true, 98.0) == Reason::None);
        // A suspend/reconnect resets startup qualification and old warnings.
        assert(warning.observe(40000000, true, true, true, false, true, 98.0) == Reason::None);
        assert(warning.observe(41000000, true, false, true, false, true, 98.0) == Reason::None);
        assert(warning.observe(42000000, true, true, true, true, true, 98.0) == Reason::None);
        assert(warning.observe(43000000, true, true, true, true, true, 98.0) == Reason::None);
        assert(warning.observe(44000000, true, true, true, true, true, 98.0) == Reason::ProcessingOverload);
        assert(warning.observe(45000000, false, true, true, true, true, 98.0) == Reason::None);
        for (const double quality : {99.01, 99.5, 100.0}) {
            ClientPacingWarning healthy;
            for (uint64_t t = 1; t <= 12; ++t)
                assert(healthy.observe(t * 1000000, true, true, true, true, true, quality) == Reason::None);
        }
        for (const bool overloaded : {false, true}) {
            ClientPacingWarning threshold;
            for (uint64_t t = 1; t <= 4; ++t)
                threshold.observe(t * 1000000, true, true, true, overloaded, true, 99.0);
            assert(threshold.observe(5000000, true, true, true, overloaded, true, 99.0) != Reason::None);
            assert(threshold.observe(6000000, true, true, true, overloaded, true, 99.01) == Reason::None);
            assert(threshold.observe(7000000, true, true, true, overloaded, true, 99.0) == Reason::None);
        }
        // Even sustained processing overload must not warn below the cap.
        ClientPacingWarning belowCap;
        for (uint64_t t = 1; t <= 12; ++t)
            assert(belowCap.observe(t * 1000000, true, true, false, true, true, 95.0) == Reason::None);
        for (uint64_t t = 13; t <= 15; ++t)
            belowCap.observe(t * 1000000, true, true, true, true, true, 99.0);
        assert(belowCap.observe(16000000, true, true, true, true, true, 99.0) == Reason::ProcessingOverload);
        assert(belowCap.observe(17000000, true, true, false, true, true, 95.0) == Reason::None);
        const auto limited = ClientPacingWarning::message(Reason::BufferLimit, true, true, false);
        assert(limited.find("HEVC") != std::string::npos && limited.find("Try Smooth") != std::string::npos);
        assert(limited.find("network") == std::string::npos);
        assert(ClientPacingWarning::message(Reason::BufferLimit, false, true, true).find("HEVC") == std::string::npos);
        assert(ClientPacingWarning::message(Reason::BufferLimit, true, false, true).find("Try Smooth") == std::string::npos);
        assert(ClientPacingWarning::message(Reason::BufferLimit, true, false, true).find("HEVC") == std::string::npos);
        assert(ClientPacingWarning::message(Reason::ProcessingOverload, true, true, false).find("Try Smooth") == std::string::npos);
    }
    QCoreApplication app(argc, argv);
    assert(argc == 2 && QDir::setCurrent(argv[1])); // Directory containing ModeSeven.ttf.
    assert(SDL_Init(SDL_INIT_TIMER) == 0);
    testHiddenUpdatePreservesConsumedHide();
    {
        OverlayManager manager;
        manager.setStatusMessage(StatusSource::Network, "network loss");
        manager.setStatusMessage(StatusSource::ClientPacing, "client pacing");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "network loss\n\nclient pacing");
        manager.setStatusMessage(StatusSource::Mouse, "mouse");
        manager.setStatusMessage(StatusSource::Network, "");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "mouse");
        manager.setStatusMessage(StatusSource::Mouse, "");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "client pacing");
        manager.setStatusMessage(StatusSource::Network, "network loss");
        manager.setStatusMessage(StatusSource::ClientPacing, "");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "network loss");
        manager.setStatusMessage(StatusSource::HostLaunch, "host display warning");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "network loss\n\nhost display warning");
        manager.setStatusMessage(StatusSource::Mouse, "mouse");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "mouse\n\nhost display warning");
        manager.setStatusMessage(StatusSource::Network, "");
        manager.setStatusMessage(StatusSource::HostLaunch, "");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "mouse");
        manager.setStatusMessage(StatusSource::Mouse, "");
        manager.setStatusMessage(StatusSource::Network, "");
        assert(!manager.isOverlayEnabled(OverlayStatusUpdate));

        const std::string packetLoss = PyroWavePacketLossWarning::Message;
        manager.setStatusMessage(StatusSource::Network, packetLoss);
        manager.setStatusMessage(StatusSource::PacketLoss, packetLoss);
        assert(manager.getOverlayText(OverlayStatusUpdate) == packetLoss);
        manager.setStatusMessage(StatusSource::Network, "network loss");
        manager.setStatusMessage(StatusSource::ClientPacing, "client pacing");
        manager.setStatusMessage(StatusSource::HostLaunch, "host display warning");
        assert(manager.getOverlayText(OverlayStatusUpdate) ==
               "network loss\n\n" + packetLoss + "\n\nclient pacing\n\nhost display warning");
        manager.setStatusMessage(StatusSource::Mouse, "mouse");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "mouse\n\nhost display warning");
        manager.setStatusMessage(StatusSource::Network, "");
        manager.setStatusMessage(StatusSource::Mouse, "");
        assert(manager.getOverlayText(OverlayStatusUpdate) == packetLoss + "\n\nclient pacing\n\nhost display warning");
        manager.setStatusMessage(StatusSource::PacketLoss, "");
        assert(manager.getOverlayText(OverlayStatusUpdate) == "client pacing\n\nhost display warning");
        manager.setStatusMessage(StatusSource::ClientPacing, "");
        manager.setStatusMessage(StatusSource::HostLaunch, "");
        assert(!manager.isOverlayEnabled(OverlayStatusUpdate));
        const auto statusColor = manager.getOverlayColor(OverlayStatusUpdate);
        assert(statusColor.r > 0 && statusColor.g == 0 && statusColor.b == 0);

        Presenter old(manager), replacement(manager);
        manager.setOverlayRenderer(&old);
        manager.updateOverlayText(OverlayDebug, "initial");
        manager.setOverlayState(OverlayDebug, true);
        old.awaitText("initial");
        {
            std::lock_guard<std::mutex> guard(old.lock);
            old.block = true;
        }
        manager.updateOverlayText(OverlayDebug, "blocked upload");
        {
            std::unique_lock<std::mutex> guard(old.lock);
            assert(old.ready.wait_for(guard, 3s, [&] { return old.entered; }));
        }
        // Producers must complete while the renderer callback remains blocked.
        // Superseded requests are coalesced instead of building an unbounded queue.
        auto producer = std::async(std::launch::async, [&] {
            for (unsigned i = 0; i < 1000; ++i)
                manager.updateOverlayText(OverlayDebug, std::to_string(i).c_str());
            manager.setOverlayState(OverlayDebug, false);
            manager.updateOverlayText(OverlayDebug, "latest");
            manager.setOverlayState(OverlayDebug, true);
        });
        assert(producer.wait_for(1s) == std::future_status::ready);
        producer.get();
        auto detached = std::async(std::launch::async, [&] { manager.setOverlayRenderer(nullptr); });
        assert(detached.wait_for(30ms) == std::future_status::timeout);
        {
            std::lock_guard<std::mutex> guard(old.lock);
            old.block = false;
            old.ready.notify_all();
        }
        assert(detached.wait_for(3s) == std::future_status::ready);
        detached.get();
        manager.setOverlayRenderer(&replacement);
        replacement.awaitText("latest");
        manager.setOverlayState(OverlayDebug, false);
        manager.updateOverlayText(OverlayDebug, "hidden");
        replacement.awaitText("hidden"); // Updating disabled text cannot cancel the hide request.
        assert(!manager.isOverlayEnabled(OverlayDebug));
        manager.setOverlayRenderer(nullptr);
        IOverlayRenderer::UpdateTiming timing;
        bool measured = false;
        while (replacement.takeOverlayTiming(timing)) {
            assert(timing.queueNs >= 0 && timing.rasterNs >= 0 && timing.dispatchNs >= 0);
            measured = true;
        }
        assert(measured && old.calls < 20);
    }
    SDL_Quit();
    std::cout << "Overlay worker isolation, coalescing, renderer lifetime, replacement and timing checks passed\n";
}
