#!/usr/bin/env swift

import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else {
    fputs("Usage: compose-dmg-background.swift source.png output.png\n", stderr)
    exit(EXIT_FAILURE)
}

let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let canvasSize = NSSize(width: 660, height: 400)

guard let source = NSImage(contentsOf: inputURL) else {
    fputs("Unable to read the DMG background.\n", stderr)
    exit(EXIT_FAILURE)
}

let canvas = NSImage(size: canvasSize)
canvas.lockFocus()
source.draw(
    in: NSRect(origin: .zero, size: canvasSize),
    from: NSRect(origin: .zero, size: source.size),
    operation: .copy,
    fraction: 1
)

let centered = NSMutableParagraphStyle()
centered.alignment = .center

let title = NSAttributedString(
    string: "CCNotify",
    attributes: [
        .font: NSFont.systemFont(ofSize: 27, weight: .semibold),
        .foregroundColor: NSColor.white.withAlphaComponent(0.96),
        .paragraphStyle: centered
    ]
)
title.draw(in: NSRect(x: 80, y: 335, width: 500, height: 40))

let subtitle = NSAttributedString(
    string: "Drag the app to the Applications folder",
    attributes: [
        .font: NSFont.systemFont(ofSize: 13, weight: .medium),
        .foregroundColor: NSColor.white.withAlphaComponent(0.62),
        .paragraphStyle: centered
    ]
)
subtitle.draw(in: NSRect(x: 80, y: 312, width: 500, height: 24))

let arrowColor = NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.12, alpha: 0.9)
arrowColor.setStroke()
arrowColor.setFill()
let arrow = NSBezierPath()
arrow.lineWidth = 4
arrow.lineCapStyle = .round
arrow.move(to: NSPoint(x: 282, y: 184))
arrow.line(to: NSPoint(x: 365, y: 184))
arrow.stroke()

let head = NSBezierPath()
head.move(to: NSPoint(x: 365, y: 184))
head.line(to: NSPoint(x: 348, y: 198))
head.line(to: NSPoint(x: 348, y: 170))
head.close()
head.fill()

canvas.unlockFocus()

guard
    let tiff = canvas.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let png = bitmap.representation(using: .png, properties: [:])
else {
    fputs("Unable to render the DMG background.\n", stderr)
    exit(EXIT_FAILURE)
}

try FileManager.default.createDirectory(
    at: outputURL.deletingLastPathComponent(),
    withIntermediateDirectories: true
)
try png.write(to: outputURL, options: .atomic)
