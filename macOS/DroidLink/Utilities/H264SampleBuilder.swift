import CoreMedia
import Foundation

/// Turns H.264 data from the phone into samples that Apple's video decoder accepts.
///
/// Android separates the units in a frame with start codes (00 00 01). Apple expects each
/// unit's length in front of it instead.
struct H264SampleBuilder {
    private var format: CMVideoFormatDescription?

    mutating func configure(with data: Data) throws {
        let units = Self.units(in: data)
        guard let sequence = units.first(where: { $0.first.map { $0 & 0x1F } == 7 }),
              let picture = units.first(where: { $0.first.map { $0 & 0x1F } == 8 }) else {
            throw ScrcpyProtocolError.invalidData
        }
        var description: CMFormatDescription?
        let status = [UInt8](sequence).withUnsafeBufferPointer { sequence in
            [UInt8](picture).withUnsafeBufferPointer { picture in
                CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil,
                    parameterSetCount: 2,
                    parameterSetPointers: [sequence.baseAddress!, picture.baseAddress!],
                    parameterSetSizes: [sequence.count, picture.count],
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &description)
            }
        }
        guard status == noErr, let description else { throw ScrcpyProtocolError.invalidData }
        format = description
    }

    func sample(from data: Data) throws -> CMSampleBuffer {
        guard let format else { throw ScrcpyProtocolError.invalidData }
        var converted = Data(capacity: data.count + 16)
        for unit in Self.units(in: data) {
            converted.appendBigEndian(UInt32(unit.count))
            converted.append(unit)
        }
        guard !converted.isEmpty else { throw ScrcpyProtocolError.invalidData }

        var block: CMBlockBuffer?
        try check(CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: converted.count, blockAllocator: nil,
            customBlockSource: nil, offsetToData: 0, dataLength: converted.count,
            flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block))
        guard let block else { throw ScrcpyProtocolError.invalidData }
        try check(converted.withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(
                with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: $0.count)
        })

        var sample: CMSampleBuffer?
        try check(CMSampleBufferCreateReady(
            allocator: nil, dataBuffer: block, formatDescription: format, sampleCount: 1,
            sampleTimingEntryCount: 0, sampleTimingArray: nil,
            sampleSizeEntryCount: 1, sampleSizeArray: [converted.count], sampleBufferOut: &sample))
        guard let sample else { throw ScrcpyProtocolError.invalidData }
        // Live video: show every frame as soon as it arrives.
        sample.sampleAttachments[0][.displayImmediately] = true
        return sample
    }

    /// Splits data at its start codes.
    static func units(in data: Data) -> [Data] {
        let bytes = [UInt8](data)
        var units: [Data] = []
        var start: Int?
        var index = 0
        while index + 2 < bytes.count {
            // A start code cannot begin at any of these three bytes, so skip them together.
            if bytes[index + 2] > 1 { index += 3; continue }
            if bytes[index] == 0, bytes[index + 1] == 0, bytes[index + 2] == 1 {
                if let start { append(from: start, to: index) }
                start = index + 3
                index += 3
            } else {
                index += 1
            }
        }
        if let start { append(from: start, to: bytes.count) }
        return units

        func append(from start: Int, to end: Int) {
            var end = end
            // Zeros before the next start code are padding, not part of the unit.
            while end > start, bytes[end - 1] == 0 { end -= 1 }
            if end > start { units.append(Data(bytes[start..<end])) }
        }
    }

    private func check(_ status: OSStatus) throws {
        guard status == noErr else { throw ScrcpyProtocolError.invalidData }
    }
}
