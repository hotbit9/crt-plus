// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef ANDROIDMICFEED_H
#define ANDROIDMICFEED_H

#include <functional>
#include <memory>
#include <string>
#include <vector>

/// One of the Mac's audio inputs, as CoreAudio lists it.
struct MacAudioInput
{
    std::string uid;            // kAudioDevicePropertyDeviceUID: what is kept, and what a feed is given
    std::string name;           // kAudioObjectPropertyName: what is shown
    bool macDefault = false;    // the Mac's default input now
};

/// The Mac's audio inputs now: every device with an input stream.
std::vector<MacAudioInput> macAudioInputs();

/// The microphone of one running Android emulator: one of the Mac's inputs,
/// heard by what records on the device.
///
/// The emulator's own microphone is not used: it follows the Mac's default
/// input only, and its capture path in the device's kernel stalls (measured,
/// emulator 37.3). Instead a helper (androidmic/CrtMic.java, built into
/// crtplus-mic.jar by androidmic/rebuild.sh) is run on the device as the
/// shell user, over `adb shell`: it registers an audio
/// policy whose mix takes every microphone recording, and plays into it what
/// this object sends on its standard input. The helper says when a recording
/// is on its mix; the Mac's input is open only then, and for HoldMs after, so
/// the next recording finds it running.
///
/// The helper is kept running for as long as this object lives: started again
/// when it ends (the emulator restarted, a snapshot was loaded, adb went
/// away), its jar sent anew each time. All of it runs on the object's own
/// threads; the callbacks are called on them.
class AndroidMicFeed
{
public:
    struct State
    {
        bool helper = false;       // the device's helper runs and has its mix
        int recordings = 0;        // recordings on the mix now
        std::string capturing;     // the UID of the Mac input open now; empty for none
        std::string error;         // why the chosen input cannot be heard, in a sentence; empty when it can
        bool operator==(const State &o) const
        {
            return helper == o.helper && recordings == o.recordings && capturing == o.capturing && error == o.error;
        }
    };
    using Changed = std::function<void(const State &)>;
    using Log = std::function<void(const std::string &)>;

    /// For the emulator adb calls `serial` ("emulator-5554"), through the adb
    /// at `adb`; `jar` is the helper's jar itself, its bytes. `changed` is called
    /// with each new state, `log`, when given, with a line for each event.
    /// `helperOptions` is added to the helper's command line, for tests
    /// ("delay=200 margin=80"; CrtMic.java lists them).
    AndroidMicFeed(std::string adb, std::string serial, std::string jar, Changed changed, Log log = {},
                   std::string helperOptions = {});
    /// Closes the Mac's input before it returns, and ends the helper, which
    /// unregisters its mix: recordings on the device go back to its own
    /// microphone. Does not wait for the helper to end; neither callback is
    /// called after it returns.
    ~AndroidMicFeed();
    AndroidMicFeed(const AndroidMicFeed &) = delete;
    AndroidMicFeed &operator=(const AndroidMicFeed &) = delete;

    /// The Mac input the device hears, by UID; empty for none (silence).
    void setInput(const std::string &uid);
    std::string input() const;
    State state() const;

    /// For tests: ends the device's helper, as if it had crashed.
    void killHelper();
    /// How many threads of feeds, living and destroyed, still run: 0 once every
    /// destroyed feed's helper has ended.
    static int liveThreads();

    static constexpr int HoldMs = 2000;

private:
    struct Impl;
    std::shared_ptr<Impl> d;
};

#endif // ANDROIDMICFEED_H
