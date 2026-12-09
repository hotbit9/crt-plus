// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9
//
// devqa's helper for what the Mac's own frameworks do and Python's standard
// library does not: reading text in a screenshot (Vision), listing the Mac's
// audio devices and playing a clip into one (Core Audio). Built once by
// devqa/machelper.py with swiftc, kept in ~/Library/Caches/devqa by the hash
// of this file.
//
//   helper ocr <image>                 -> JSON [{"text", "confidence", "x", "y", "w", "h"}]
//                                         in the image's pixels, (0, 0) at its top left
//   helper audio-devices               -> JSON [{"id", "uid", "name", "inputs", "outputs"}]
//   helper play <file> <device>        -> plays the file to that output device (its uid or
//                                         name), returns once it has played; prints {"seconds"}
//
// Every failure prints one line on standard error and exits 1.

import AVFoundation
import CoreAudio
import Foundation
import ImageIO
import Vision

func fail(_ message: String) -> Never {
    FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
    exit(1)
}

func printJSON(_ value: Any) {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else {
        fail("could not write the answer as JSON")
    }
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write("\n".data(using: .utf8)!)
}

// MARK: - ocr

func ocr(_ path: String) {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fail("could not read the image \(path)")
    }
    let width = Double(image.width), height = Double(image.height)
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    // Words as written on screen, not corrected into others.
    request.usesLanguageCorrection = false
    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    do {
        try handler.perform([request])
    } catch {
        fail("text recognition failed: \(error.localizedDescription)")
    }
    var found: [[String: Any]] = []
    for observation in request.results ?? [] {
        guard let best = observation.topCandidates(1).first else { continue }
        // Vision's box is normalized, its origin at the bottom left.
        let box = observation.boundingBox
        found.append([
            "text": best.string,
            "confidence": Double(best.confidence),
            "x": (box.minX * width).rounded(),
            "y": ((1 - box.maxY) * height).rounded(),
            "w": (box.width * width).rounded(),
            "h": (box.height * height).rounded(),
        ])
    }
    printJSON(found)
}

// MARK: - audio devices

func property<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                 _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal, _ empty: T) -> T? {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                             mElement: kAudioObjectPropertyElementMain)
    var value = empty
    var size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
    }
    return status == noErr ? value : nil
}

func stringProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String {
    var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let text = value else {
        return ""
    }
    return text.takeRetainedValue() as String
}

func channels(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: scope,
                                             mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { raw.deallocate() }
    guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return 0 }
    let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + Int($1.mNumberChannels) }
}

func audioDevices() -> [(id: AudioObjectID, uid: String, name: String, inputs: Int, outputs: Int)] {
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
    return ids.map { id in
        (id, stringProperty(id, kAudioDevicePropertyDeviceUID), stringProperty(id, kAudioObjectPropertyName),
         channels(id, kAudioObjectPropertyScopeInput), channels(id, kAudioObjectPropertyScopeOutput))
    }
}

// MARK: - play

func play(_ path: String, _ deviceName: String) {
    let devices = audioDevices().filter { $0.outputs > 0 }
    let named = devices.filter { $0.uid == deviceName }
    let matches = named.isEmpty ? devices.filter { $0.name == deviceName } : named
    guard matches.count == 1 else {
        fail("no single audio output named \(deviceName); the outputs are: "
             + devices.map { "\($0.name) (\($0.uid))" }.joined(separator: ", "))
    }
    var device = matches[0].id
    let file: AVAudioFile
    do {
        file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    } catch {
        fail("could not read the clip \(path): \(error.localizedDescription)")
    }
    let engine = AVAudioEngine()
    // The output device is the engine's output unit's, set before it starts;
    // the Mac's default output is left as it is.
    guard let unit = engine.outputNode.audioUnit else { fail("the audio engine has no output unit") }
    let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                      &device, UInt32(MemoryLayout<AudioObjectID>.size))
    if status != noErr { fail("could not play to \(deviceName): Core Audio error \(status)") }
    let player = AVAudioPlayerNode()
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: file.processingFormat)
    let finished = DispatchSemaphore(value: 0)
    player.scheduleFile(file, at: nil, completionCallbackType: .dataPlayedBack) { _ in finished.signal() }
    do {
        try engine.start()
    } catch {
        fail("could not start playing: \(error.localizedDescription)")
    }
    player.play()
    let seconds = Double(file.length) / file.processingFormat.sampleRate
    if finished.wait(timeout: .now() + seconds + 10) == .timedOut { fail("the clip did not finish playing") }
    engine.stop()
    printJSON(["seconds": seconds])
}

// MARK: - main

let arguments = CommandLine.arguments
switch arguments.count > 1 ? arguments[1] : "" {
case "ocr" where arguments.count == 3:
    ocr(arguments[2])
case "audio-devices" where arguments.count == 2:
    printJSON(audioDevices().map { ["id": Int($0.id), "uid": $0.uid, "name": $0.name, "inputs": $0.inputs,
                                    "outputs": $0.outputs] as [String: Any] })
case "play" where arguments.count == 4:
    play(arguments[2], arguments[3])
default:
    fail("usage: helper ocr <image> | audio-devices | play <file> <device uid or name>")
}
