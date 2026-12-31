// SPDX-License-Identifier: GPL-3.0-or-later
//
// Records the windows of one app, and nothing else on the screen, for the loops of the welcome
// tour. Unlike `screencapture -l` it leaves the real pointer out and takes sheets and popovers,
// which are windows of their own.
//
// Usage: tour-record <pid> <signal file> <output.mov>
// (run by native/scripts/tour-videos.sh)
//
// The app and this tool talk through the signal file:
//   app:  [tour] area x,y,w,h    the part of the screen to record, in points from the top left
//   tool: [tour] recording       frames are coming in
//   app:  [tour] begin <time>    the loop's first moment, on the clock of CACurrentMediaTime
//   app:  [tour] cut <time>, [tour] resume <time>    a wait to leave out, any number of times
//   app:  [tour] end <time>
// Prints, in seconds: from the movie's start to begin, from begin to end, and the waits as
// "from-to,from-to" counted from begin, or "none".

import AVFoundation
import AppKit
import ScreenCaptureKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("tour-record: \(message)\n".utf8))
    exit(1)
}

let arguments = CommandLine.arguments
guard arguments.count == 4, let pid = pid_t(arguments[1]) else {
    fail("usage: tour-record <pid> <signal file> <output.mov>")
}
let signalPath = arguments[2]
let output = URL(fileURLWithPath: arguments[3])

/// What follows each `[tour] <key> ` in the signal file.
func signals(_ key: String) -> [String] {
    guard let text = try? String(contentsOfFile: signalPath, encoding: .utf8) else { return [] }
    let prefix = "[tour] \(key) "
    return text.split(separator: "\n").filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }
}

func signal(_ key: String) -> String? { signals(key).last }

func waitForSignal(_ key: String, seconds: Double) async -> String {
    let deadline = Date.now.addingTimeInterval(seconds)
    while Date.now < deadline {
        if let value = signal(key) { return value }
        try? await Task.sleep(for: .milliseconds(20))
    }
    fail("no \"\(key)\" from the app within \(seconds) s")
}

final class Writer: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "tour-record")
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    /// The first frame's time, on the clock of CACurrentMediaTime.
    private(set) var firstFrame: CMTime?

    init(url: URL, width: Int, height: Int) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.proRes422, AVVideoWidthKey: width, AVVideoHeightKey: height,
            ])
        input.expectsMediaDataInRealTime = true
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard
            let info = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete
        else { return }
        if firstFrame == nil {
            firstFrame = buffer.presentationTimeStamp
            writer.startSession(atSourceTime: buffer.presentationTimeStamp)
        }
        if input.isReadyForMoreMediaData {
            input.append(buffer)
        } else {
            FileHandle.standardError.write(Data("tour-record: dropped a frame\n".utf8))
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { fail("stopped: \(error)") }

    func finish() async {
        queue.sync { input.markAsFinished() }
        await writer.finishWriting()
        if writer.status != .completed { fail("could not write: \(String(describing: writer.error))") }
    }
}

let area = await waitForSignal("area", seconds: 30).split(separator: ",").compactMap { Double($0) }
guard area.count == 4 else { fail("bad area") }
let rect = CGRect(x: area[0], y: area[1], width: area[2], height: area[3])

let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
guard let app = content.applications.first(where: { $0.processID == pid }) else { fail("no app with pid \(pid)") }
guard let display = content.displays.first(where: { $0.frame.contains(rect) }) else {
    fail("the area \(rect) is not inside one display")
}
let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
let configuration = SCStreamConfiguration()
configuration.sourceRect = rect.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
configuration.width = Int(rect.width * 2)
configuration.height = Int(rect.height * 2)
configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
configuration.showsCursor = false
configuration.queueDepth = 8
configuration.pixelFormat = kCVPixelFormatType_32BGRA
configuration.colorSpaceName = CGColorSpace.sRGB

try? FileManager.default.removeItem(at: output)
let writer = try Writer(url: output, width: configuration.width, height: configuration.height)
let stream = SCStream(filter: filter, configuration: configuration, delegate: writer)
try stream.addStreamOutput(writer, type: .screen, sampleHandlerQueue: writer.queue)
try await stream.startCapture()
while writer.queue.sync(execute: { writer.firstFrame }) == nil { try await Task.sleep(for: .milliseconds(20)) }
if let handle = FileHandle(forWritingAtPath: signalPath) {
    handle.seekToEndOfFile()
    handle.write(Data("[tour] recording 1\n".utf8))
    try handle.close()
}

let end = await waitForSignal("end", seconds: 150)
try await Task.sleep(for: .milliseconds(400))
try await stream.stopCapture()
await writer.finish()
guard let begin = signal("begin").flatMap(Double.init), let end = Double(end),
    let first = writer.queue.sync(execute: { writer.firstFrame })?.seconds
else { fail("bad times") }
let waits = zip(signals("cut"), signals("resume")).map { cut, resume in
    String(format: "%.4f-%.4f", (Double(cut) ?? begin) - begin, (Double(resume) ?? begin) - begin)
}
print(
    String(format: "%.4f %.4f ", begin - first, end - begin) + (waits.isEmpty ? "none" : waits.joined(separator: ",")))
