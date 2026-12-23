import CoreAudio
import XCTest
@testable import Sarvkrit

/// Which buffer the mixer plays, and how it lands on the output's channels.
///
/// Only the copying, on buffers made here: creating a real tap needs a playing app, an output
/// device and the system-audio permission.
final class AudioProcessTapTests: XCTestCase {
    private typealias Buffer = (channels: Int, samples: [Float])

    /// Runs one render and returns each output buffer. Outputs start as noise, so a sample that is
    /// never written shows up.
    private func mix(
        input: [Buffer], outputChannels: [Int], frames: Int = 2, gain: Float = 1
    ) -> (output: [[Float]], heard: Bool) {
        let source = make(input)
        let destination = make(outputChannels.map { ($0, Array(repeating: 9, count: $0 * frames)) })
        defer { release(source); release(destination) }
        let heard = AudioProcessTap.mix(input: source, output: destination, gain: gain)
        let output = destination.map { buffer in
            Array(UnsafeBufferPointer(
                start: buffer.mData!.assumingMemoryBound(to: Float.self),
                count: Int(buffer.mDataByteSize) / MemoryLayout<Float>.size))
        }
        return (output, heard)
    }

    private func make(_ buffers: [Buffer]) -> UnsafeMutableAudioBufferListPointer {
        let list = AudioBufferList.allocate(maximumBuffers: max(1, buffers.count))
        list.count = buffers.count
        for (index, buffer) in buffers.enumerated() {
            let data = UnsafeMutablePointer<Float>.allocate(capacity: buffer.samples.count)
            data.initialize(from: buffer.samples, count: buffer.samples.count)
            list[index] = AudioBuffer(
                mNumberChannels: UInt32(buffer.channels),
                mDataByteSize: UInt32(buffer.samples.count * MemoryLayout<Float>.size),
                mData: data)
        }
        return list
    }

    private func release(_ list: UnsafeMutableAudioBufferListPointer) {
        for buffer in list { buffer.mData?.assumingMemoryBound(to: Float.self).deallocate() }
        free(list.unsafeMutablePointer)
    }

    private let app: Buffer = (2, [0.1, 0.2, 0.3, 0.4])

    func testAPlainStereoOutputIsCopiedAndScaled() {
        let result = mix(input: [app], outputChannels: [2], gain: 0.5)
        XCTAssertEqual(result.output, [[0.05, 0.1, 0.15, 0.2]])
        XCTAssertTrue(result.heard)
    }

    func testADeviceWithItsOwnMicrophonePlaysTheAppAndNotTheMicrophone() {
        let result = mix(input: [(1, [0.7, 0.7]), app], outputChannels: [2])
        XCTAssertEqual(result.output, [app.samples])
    }

    func testAMicrophoneDoesNotHideASilentTap() {
        let result = mix(input: [(1, [0.7, 0.7]), (2, [0, 0, 0, 0])], outputChannels: [2])
        XCTAssertFalse(result.heard, "a silent tap is the only sign of a denied permission")
        XCTAssertEqual(result.output, [[0, 0, 0, 0]])
    }

    func testAnOutputSplitIntoOneBufferPerChannelKeepsLeftAndRight() {
        let result = mix(input: [app], outputChannels: [1, 1])
        XCTAssertEqual(result.output, [[0.1, 0.3], [0.2, 0.4]])
    }

    func testASingleChannelOutputGetsBothSides() {
        let result = mix(input: [app], outputChannels: [1])
        XCTAssertEqual(result.output[0][0], 0.15, accuracy: 1e-6)
        XCTAssertEqual(result.output[0][1], 0.35, accuracy: 1e-6)
    }

    func testChannelsPastTheSecondAreSilent() {
        let result = mix(input: [app], outputChannels: [4])
        XCTAssertEqual(result.output, [[0.1, 0.2, 0, 0, 0.3, 0.4, 0, 0]])
    }

    func testAShortTapBufferLeavesSilenceNotNoise() {
        let result = mix(input: [(2, [0.1, 0.2])], outputChannels: [2])
        XCTAssertEqual(result.output, [[0.1, 0.2, 0, 0]])
    }

    func testNoInputIsNotHeard() {
        XCTAssertFalse(mix(input: [], outputChannels: [2]).heard)
    }
}
