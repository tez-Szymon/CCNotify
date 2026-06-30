#!/usr/bin/env swift

import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: create-icns.swift AppIcon.iconset AppIcon.icns\n", stderr)
    exit(EXIT_FAILURE)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let chunks = [
    ("icp4", "icon_16x16.png"),
    ("icp5", "icon_32x32.png"),
    ("icp6", "icon_32x32@2x.png"),
    ("ic07", "icon_128x128.png"),
    ("ic08", "icon_256x256.png"),
    ("ic09", "icon_512x512.png"),
    ("ic10", "icon_512x512@2x.png")
]

func bigEndianBytes(_ value: UInt32) -> [UInt8] {
    let bigEndian = value.bigEndian
    return withUnsafeBytes(of: bigEndian) { Array($0) }
}

var output = Data("icns".utf8)
output.append(contentsOf: [0, 0, 0, 0])

for (type, filename) in chunks {
    let png = try Data(contentsOf: iconsetURL.appendingPathComponent(filename))
    output.append(Data(type.utf8))
    output.append(contentsOf: bigEndianBytes(UInt32(png.count + 8)))
    output.append(png)
}

output.replaceSubrange(4..<8, with: bigEndianBytes(UInt32(output.count)))
try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try output.write(to: outputURL, options: .atomic)
