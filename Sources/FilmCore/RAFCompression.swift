// SPDX-License-Identifier: GPL-3.0-only
// Fujifilm predictor and residual coding adapted from LibRaw's fuji_compressed.cpp
// Copyright (C) 2016-2019 Alexey Danilchenko
// Copyright (C) 2016-2026 LibRaw LLC
// LibRaw adaptation by Alex Tutubalin. FilmDragon, 2026-12-29: Swift rewrite,
// checked in-memory RAF container, independent strip readers and native RAW handoff.
// This adaptation uses the GNU General Public License, version 3. See LICENSE.

import Foundation

/// Expand only the sensor strip of a single-frame compressed X-Trans RAF.
/// The original camera ID, crop, orientation, black levels, WB, lens data and
/// embedded preview stay intact. Core Image still performs all development.
struct RAFCompression {
    private let source: Data
    private let width, height, bits, tiff, payload, byteCountField: Int
    private let mosaic: [UInt8]
    private let strips: [Range<Int>]
    private let quantizers: Int?
    private static let stripWidth = 768

    init?(_ data: Data) {
        guard data.startIndex == 0, data.count >= 148, data.starts(with: CameraRAW.rafSignature) else { return nil }
        func be(_ p: Int) -> Int { (Int(data[p]) << 8) | Int(data[p+1]) }
        func long(_ p: Int) -> Int { (be(p) << 16) | be(p+2) }
        func le(_ p: Int) -> Int { Int(data[p]) | (Int(data[p+1]) << 8) }
        func value(_ p: Int) -> Int { le(p) | (le(p+2) << 16) }

        let tiff = long(100), length = long(104), mode = long(108)
        let meta = long(92), metaEnd = meta + long(96)
        guard mode == 2 || mode == 3, length == long(112), length >= 64,
              long(84) >= 148, long(84) + long(88) <= meta,
              meta + 4 <= metaEnd, metaEnd <= tiff, tiff <= 64 << 20,
              tiff + length == data.count, value(tiff) == 0x002a4949 else { return nil }

        // The file stores the absolute sensor tile in reverse scanning order.
        var tile = [UInt8]()
        var cursor = meta + 4
        guard long(meta) <= (metaEnd - cursor) / 4 else { return nil }
        for _ in 0..<long(meta) {
            guard cursor + 4 <= metaEnd else { return nil }
            let tag = be(cursor), size = be(cursor+2)
            cursor += 4
            guard cursor + size <= metaEnd else { return nil }
            if tag == 0x131, size == 36 { tile = Array(data[cursor..<cursor+size].reversed()) }
            cursor += size
        }
        guard tile.count == 36, tile.filter({ $0 == 0 }).count == 8,
              tile.filter({ $0 == 1 }).count == 20, tile.filter({ $0 == 2 }).count == 8 else { return nil }

        // Only accept scalar LONG / IFD entries in the little-endian Fuji RAW IFD.
        func field(_ tag: Int, in directory: Int) -> Int? {
            guard directory >= tiff + 8, directory + 2 <= data.count else { return nil }
            let n = le(directory)
            guard directory + 2 + n*12 <= data.count else { return nil }
            for i in 0..<n {
                let p = directory + 2 + i*12
                if le(p) == tag, le(p+2) == (tag == 0xf000 ? 13 : 4), value(p+4) == 1 { return p+8 }
            }
            return nil
        }
        guard let sub = field(0xf000, in: tiff + value(tiff+4)) else { return nil }
        let raw = tiff + value(sub)
        guard let w = field(0xf001, in: raw), let h = field(0xf002, in: raw),
              let b = field(0xf003, in: raw), let offset = field(0xf007, in: raw),
              let size = field(0xf008, in: raw) else { return nil }
        let p = tiff + value(offset)
        guard p >= raw + 2 + le(raw)*12, p <= tiff + 65536,
              p + value(size) == data.count, p + 16 <= data.count,
              be(p) == 0x4953, data[p+2] == 3-mode, data[p+3] == 16 else { return nil }
        let bits = Int(data[p+4]), height = be(p+5), width = be(p+9)
        let count = Int(data[p+13]), lines = be(p+14)
        guard bits == value(b), [12,14,16].contains(bits),
              width == value(w), height == value(h), width % 24 == 0,
              width >= Self.stripWidth, lines > 0, height == 6*lines, width*height <= 64_000_000,
              be(p+11) == Self.stripWidth, count == (width+Self.stripWidth-1)/Self.stripWidth,
              be(p+7) == count*Self.stripWidth else { return nil }

        // Both the strip directory and each lossy quantizer row are 16-byte aligned.
        let table = p + 16 + ((count*4 + 15) & ~15)
        cursor = table + (mode == 3 ? count * ((lines + 15) & ~15) : 0)
        guard cursor <= data.count else { return nil }
        var ranges = [Range<Int>]()
        for i in 0..<count {
            let size = long(p+16+i*4)
            guard size >= lines * Self.stripWidth * 6 / 8, cursor + size <= data.count else { return nil }
            ranges.append(cursor..<cursor+size)
            cursor += size
        }
        guard cursor == data.count else { return nil }
        source = data
        self.tiff = tiff
        payload = p
        byteCountField = size
        self.width = width
        self.height = height
        self.bits = bits
        mosaic = tile
        strips = ranges
        quantizers = mode == 3 ? table : nil
    }

    func expanded() -> Data? {
        let byteCount = width * height * 2
        let length = UInt32(payload - tiff + byteCount)
        var result = Data(count: payload + byteCount)
        let success = result.withUnsafeMutableBytes { (dest: UnsafeMutableRawBufferPointer) in
            source.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
                dest.copyMemory(from: UnsafeRawBufferPointer(rebasing: input[..<payload]))
                dest.storeBytes(of: length.bigEndian, toByteOffset: 104, as: UInt32.self)
                dest.storeBytes(of: UInt32(0), toByteOffset: 108, as: UInt32.self)
                dest.storeBytes(of: length.bigEndian, toByteOffset: 112, as: UInt32.self)
                dest.storeBytes(of: UInt32(byteCount).littleEndian, toByteOffset: byteCountField, as: UInt32.self)

                // Each worker owns disjoint columns and one status byte. All finish
                // before either Data buffer leaves its scoped pointer access.
                nonisolated(unsafe) let pixels = UnsafeMutableRawBufferPointer(rebasing: dest[payload...])
                nonisolated(unsafe) let bytes = input
                return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: strips.count) { status in
                    nonisolated(unsafe) let flags = status
                    DispatchQueue.concurrentPerform(iterations: strips.count) { index in
                        let strip = UnsafeRawBufferPointer(rebasing: bytes[strips[index]])
                        var decoder = RAFStrip(bytes: strip, depth: bits)
                        let x = index * Self.stripWidth
                        let length = min(Self.stripWidth, width - x)
                        let q = quantizers.map { $0 + index * ((height/6 + 15) & ~15) }
                        for group in 0..<height/6 {
                            let level = q.map { Int(bytes[$0+group]) } ?? 0
                            guard decoder.readRows(quantizer: level) else { flags[index] = 0; return }
                            decoder.writeRows(to: pixels, at: group*6*width+x, stride: width,
                                              count: length, tile: mosaic)
                        }
                        flags[index] = 1
                    }
                    return flags.allSatisfy { $0 == 1 }
                }
            }
        }
        return success ? result : nil
    }
}

private struct RAFBits {
    let data: UnsafeRawBufferPointer
    var offset = 0
    private var pending: UInt64 = 0
    private var count = 0

    init(_ bytes: UnsafeRawBufferPointer) { data = bytes }

    // Keep the next bit at the MSB. No speculative load across strip boundaries.
    @inline(__always) mutating func read(_ n: Int) -> Int? {
        while count < n {
            guard offset < data.count else { return nil }
            pending |= UInt64(data[offset]) << (56-count)
            offset += 1
            count += 8
        }
        let value = Int(pending >> (64-n))
        pending <<= n
        count -= n
        return value
    }

    @inline(__always) mutating func zeros() -> Int? {
        while pending == 0 {
            guard count <= 56, offset < data.count else { return nil }
            pending = UInt64(data[offset]) << (56-count)
            offset += 1
            count += 8
        }
        let n = pending.leadingZeroBitCount
        pending <<= n+1
        count -= n+1
        return n
    }
}

private struct RAFStrip {
    private struct Stat {
        var sum: Int
        var visits = 1

        mutating func record(_ residual: Int) {
            sum += abs(residual)
            if visits == 64 { sum >>= 1; visits >>= 1 }
            visits += 1
        }

        var suffix: Int {
            guard sum > visits else { return 0 }
            return min(15, Int.bitWidth - ((sum-1)/visits).leadingZeroBitCount)
        }
    }

    private struct Coding {
        let q, levels, escape: Int
        init(_ q: Int, _ maxValue: Int) {
            self.q = q
            levels = (maxValue+2*q)/(2*q+1)+1
            escape = Int.bitWidth - (levels-1).leadingZeroBitCount
        }

        func bin(_ delta: Int) -> Int {
            let m = abs(delta)
            if m <= q { return 0 }
            let b = m < 3*q+18 ? 1 : m < 5*q+67 ? 2 : m < 7*q+276 ? 3 : 4
            return delta < 0 ? -b : b
        }
    }

    // Two previous rows per plane, then three red, six green or three blue
    // rows. Each plane holds two samples per three sensor columns plus guards.
    private static let pitch = 514
    private var plane = [Int](repeating: 0, count: 18*pitch)
    private var reader: RAFBits
    private let depth, limit: Int
    private var codes: [Coding]
    private var stats = [Stat](repeating: Stat(sum: 0), count: 6*(41+3*5))

    init(bytes: UnsafeRawBufferPointer, depth: Int) {
        reader = RAFBits(bytes)
        self.depth = depth
        let maxValue = (1 << depth)-1
        limit = maxValue
        codes = [0,0,1,2].map { Coding($0, maxValue) }
        for i in codes.indices { reset(i) }
    }

    private mutating func reset(_ table: Int) {
        let start = table == 0 ? 0 : 6*41+(table-1)*30
        let length = table == 0 ? 6*41 : 30
        let initial = Stat(sum: max(2,(codes[table].levels+32) >> 6))
        for i in start..<start+length { stats[i] = initial }
    }

    // The small-gradient contexts persist across changes to the main
    // quantizer. Each parity has a separate bank for each row modulo three.
    @inline(__always) private mutating func sample(_ prediction: Int, _ a: Int, _ b: Int, _ bank: Int) -> Int? {
        let main = codes[0].q
        let magnitude = abs(a)+abs(b)
        let table = main > 0 && magnitude <= 5 ? 1 :
                    main > 1 && magnitude <= 6 ? 2 :
                    main > 2 && magnitude <= 7 ? 3 : 0
        let code = codes[table]
        let gradient = (table == 0 ? 9 : 3)*code.bin(a) + code.bin(b)
        let index = (table == 0 ? bank*41 : 6*41+(table-1)*30+bank*5) + abs(gradient)
        guard let zeros = reader.zeros(), zeros < depth*4 else { return nil }
        let encoded: Int
        if zeros < depth*4-code.escape-1 {
            let k = stats[index].suffix
            guard let tail = reader.read(k) else { return nil }
            encoded = (zeros << k) | tail
        } else {
            guard let full = reader.read(code.escape) else { return nil }
            encoded = full + 1
        }
        guard encoded < code.levels else { return nil }
        let residual = (encoded >> 1) ^ -(encoded & 1)
        stats[index].record(residual)
        let step = 2*code.q+1
        var value = prediction + (gradient < 0 ? -residual : residual)*step
        if value < -code.q { value += code.levels*step }
        if value > limit+code.q { value -= code.levels*step }
        return min(limit,max(0,value))
    }

    @inline(__always) private mutating func even(_ p: Int, _ bank: Int, _ stored: Bool) -> Bool {
        let up = p-Self.pitch
        let b = plane[up], c = plane[up-1], d = plane[up+1], f = plane[up-Self.pitch]
        let left = abs(c-b), right = abs(d-b), top = abs(f-b)
        let pair = left > max(right,top) ? f+d : right > max(left,top) ? f+c : c+d
        let predicted = (pair+2*b) >> 2
        if !stored { plane[p] = predicted; return true }
        guard let value = sample(predicted,b-f,c-b,bank) else { return false }
        plane[p] = value
        return true
    }

    @inline(__always) private mutating func odd(_ p: Int, _ bank: Int) -> Bool {
        let up = p-Self.pitch
        let b = plane[up], c = plane[up-1], d = plane[up+1]
        let left = plane[p-1], right = plane[p+1]
        let peak = b > max(c,d) || b < min(c,d)
        let predicted = peak ? (left+right+2*b) >> 2 : (left+right) >> 1
        guard let value = sample(predicted,b-c,c-left,bank+3) else { return false }
        plane[p] = value
        return true
    }

    // Plane rows, then two-bit masks for stored samples at even x = 0,2 mod 4.
    private static let pairs = [(2,7,0,3), (8,15,3,0), (3,9,2,0),
                                (10,16,3,1), (4,11,1,3), (12,17,0,2)]

    mutating func readRows(quantizer: Int) -> Bool {
        if codes[0].q != quantizer {
            codes[0] = Coding(quantizer, limit)
            reset(0)
        }
        let pitch = Self.pitch
        for (row,pair) in Self.pairs.enumerated() {
            let a = pair.0*pitch+1, b = pair.1*pitch+1, bank = row%3
            for p in [a,b] {
                plane[p-1] = plane[p-pitch]
                plane[p+512] = plane[p-pitch+511]
            }
            // Odd samples follow the even stream with a four-pair delay.
            for x in stride(from: 0, to: 520, by: 2) {
                if x < 512 {
                    let bit = 1 << ((x >> 1) & 1)
                    guard even(a+x,bank,pair.2 & bit != 0),
                          even(b+x,bank,pair.3 & bit != 0) else { return false }
                }
                if x >= 8 {
                    guard odd(a+x-7,bank), odd(b+x-7,bank) else { return false }
                }
            }
        }
        return true
    }

    mutating func writeRows(to out: UnsafeMutableRawBufferPointer, at start: Int,
                            stride: Int, count: Int, tile: [UInt8]) {
        for y in 0..<6 {
            let rows = [2+y/2, 7+y, 15+y/2]
            for x in 0..<count {
                let row = rows[Int(tile[y*6+x%6])]
                let col = (x/3)*2 + (x%3 == 0 ? 0 : 1)
                let pixel = UInt16(plane[row*Self.pitch+1+col])
                out.storeBytes(of: pixel.littleEndian, toByteOffset: 2*(start+y*stride+x), as: UInt16.self)
            }
        }
        for (first,last) in [(0,3),(5,11),(13,16)] {
            for i in 0..<2*Self.pitch { plane[first*Self.pitch+i] = plane[last*Self.pitch+i] }
        }
    }
}
