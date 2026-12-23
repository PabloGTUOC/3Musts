#!/usr/bin/env swift

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Color Helpers

struct RGBColor {
    let r: CGFloat
    let g: CGFloat
    let b: CGFloat

    init(hex: UInt32) {
        self.r = CGFloat((hex >> 16) & 0xFF) / 255.0
        self.g = CGFloat((hex >> 8) & 0xFF) / 255.0
        self.b = CGFloat(hex & 0xFF) / 255.0
    }

    init(gray: CGFloat) {
        self.r = gray
        self.g = gray
        self.b = gray
    }

    var cgColor: CGColor {
        CGColor(
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            components: [r, g, b, 1.0]
        )!
    }
}

// MARK: - Geometry

private struct CircleSpec {
    let center: CGPoint
    let radius: CGFloat
    let color: RGBColor
}

private func circleSpecs(
    canvasSize: CGFloat,
    logoSize: CGFloat,
    topColor: RGBColor,
    leftColor: RGBColor,
    rightColor: RGBColor
) -> [CircleSpec] {
    let radius = logoSize * 0.28
    let offset = logoSize * 0.20
    // Optical vertical centering: bounding box spans [-0.48, +0.416] * logoSize -> midpoint -0.032
    let opticalShiftY = logoSize * 0.032
    let cx = canvasSize / 2.0
    let cy = canvasSize / 2.0 + opticalShiftY

    return [
        // Top: Stretch (clay)
        CircleSpec(
            center: CGPoint(x: cx, y: cy - offset),
            radius: radius,
            color: topColor
        ),
        // Bottom-left: Meditate (indigo)
        CircleSpec(
            center: CGPoint(x: cx - offset * 0.92, y: cy + offset * 0.68),
            radius: radius,
            color: leftColor
        ),
        // Bottom-right: Move (green)
        CircleSpec(
            center: CGPoint(x: cx + offset * 0.92, y: cy + offset * 0.68),
            radius: radius,
            color: rightColor
        ),
    ]
}

// MARK: - Rendering

private func makeSRGBContext(size: Int) -> CGContext {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Failed to create sRGB CGContext")
    }
    // Flip to top-left origin to match SwiftUI layout coordinates
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    return ctx
}

private func makeAlphaMask(size: Int, circles: [CircleSpec]) -> CGImage {
    let graySpace = CGColorSpaceCreateDeviceGray()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size,
        space: graySpace,
        bitmapInfo: CGImageAlphaInfo.none.rawValue
    ) else {
        fatalError("Failed to create grayscale mask CGContext")
    }
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: 1, y: -1)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let fullRect = CGRect(x: 0, y: 0, width: size, height: size)
    ctx.setFillColor(gray: 0.0, alpha: 1.0)
    ctx.fill(fullRect)

    ctx.setFillColor(gray: 1.0, alpha: 1.0)
    for circle in circles {
        let rect = CGRect(
            x: circle.center.x - circle.radius,
            y: circle.center.y - circle.radius,
            width: circle.radius * 2,
            height: circle.radius * 2
        )
        ctx.fillEllipse(in: rect)
    }

    guard let image = ctx.makeImage() else {
        fatalError("Failed to create mask image")
    }
    return image
}

private func renderMultipliedLayer(size: Int, baseColor: RGBColor, circles: [CircleSpec]) -> CGImage {
    let ctx = makeSRGBContext(size: size)
    let fullRect = CGRect(x: 0, y: 0, width: size, height: size)

    ctx.setFillColor(baseColor.cgColor)
    ctx.fill(fullRect)

    ctx.setBlendMode(.multiply)
    for circle in circles {
        let rect = CGRect(
            x: circle.center.x - circle.radius,
            y: circle.center.y - circle.radius,
            width: circle.radius * 2,
            height: circle.radius * 2
        )
        ctx.setFillColor(circle.color.cgColor)
        ctx.fillEllipse(in: rect)
    }

    guard let image = ctx.makeImage() else {
        fatalError("Failed to render multiplied layer")
    }
    return image
}

private func renderIcon(
    size: Int = 1024,
    logoSize: CGFloat = 720,
    background: RGBColor,
    multiplyBase: RGBColor?,
    topColor: RGBColor,
    leftColor: RGBColor,
    rightColor: RGBColor
) -> CGImage {
    let circles = circleSpecs(
        canvasSize: CGFloat(size),
        logoSize: logoSize,
        topColor: topColor,
        leftColor: leftColor,
        rightColor: rightColor
    )

    if let multiplyBase {
        // Dark / Watch / Tinted backgrounds: render multiply blends over a light base,
        // then clip to the union alpha mask over the dark background so circles stay vibrant
        // while intersections still read as darker blends.
        let ctx = makeSRGBContext(size: size)
        let fullRect = CGRect(x: 0, y: 0, width: size, height: size)
        ctx.setFillColor(background.cgColor)
        ctx.fill(fullRect)

        let foreground = renderMultipliedLayer(size: size, baseColor: multiplyBase, circles: circles)
        let mask = makeAlphaMask(size: size, circles: circles)

        // Flip back briefly for CGContext.clip(to:mask:) which expects unflipped device coords
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(size))
        ctx.scaleBy(x: 1, y: -1)
        ctx.clip(to: fullRect, mask: mask)
        ctx.draw(foreground, in: fullRect)
        ctx.restoreGState()

        guard let finalImage = ctx.makeImage() else {
            fatalError("Failed to finalize masked icon")
        }
        return finalImage
    } else {
        // Light background: multiply directly onto warm paper
        return renderMultipliedLayer(size: size, baseColor: background, circles: circles)
    }
}

private func writePNG(_ image: CGImage, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "make-icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot create destination for \(url.path)"])
    }
    CGImageDestinationAddImage(dest, image, nil)
    if !CGImageDestinationFinalize(dest) {
        throw NSError(domain: "make-icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to write PNG at \(url.path)"])
    }
}

private func writeJSON(_ object: Any, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    var text = String(data: data, encoding: .utf8) ?? ""
    text.append("\n")
    try text.write(to: url, atomically: true, encoding: .utf8)
}

// MARK: - Main

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let iosRootURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()

let warmPaper = RGBColor(hex: 0xF7F4EF)
let darkInk = RGBColor(hex: 0x0E0F12)
let pureBlack = RGBColor(hex: 0x000000)

let clayLight = RGBColor(hex: 0xE0714F)
let indigoLight = RGBColor(hex: 0x5B5BD6)
let greenLight = RGBColor(hex: 0x2FA36B)

// Dark tokens from Theme.swift
let clayDark = RGBColor(hex: 0xF08A6A)
let indigoDark = RGBColor(hex: 0x8B8BFF)
let greenDark = RGBColor(hex: 0x45C98A)

// 1. iOS Assets.xcassets
let iosAssetsURL = iosRootURL.appendingPathComponent("ThreeMusts/Assets.xcassets")
let iosAppIconURL = iosAssetsURL.appendingPathComponent("AppIcon.appiconset")

let iosLightImage = renderIcon(
    size: 1024,
    logoSize: 720,
    background: warmPaper,
    multiplyBase: nil,
    topColor: clayLight,
    leftColor: indigoLight,
    rightColor: greenLight
)

let iosDarkImage = renderIcon(
    size: 1024,
    logoSize: 720,
    background: darkInk,
    multiplyBase: RGBColor(hex: 0xFFFFFF),
    topColor: clayDark,
    leftColor: indigoDark,
    rightColor: greenDark
)

// iOS 18 Tinted: high-luminance grayscale circles on black with darker multiply overlaps
let iosTintedImage = renderIcon(
    size: 1024,
    logoSize: 720,
    background: pureBlack,
    multiplyBase: RGBColor(gray: 1.0),
    topColor: RGBColor(gray: 0.94),
    leftColor: RGBColor(gray: 0.80),
    rightColor: RGBColor(gray: 0.87)
)

try writePNG(iosLightImage, to: iosAppIconURL.appendingPathComponent("AppIcon.png"))
try writePNG(iosDarkImage, to: iosAppIconURL.appendingPathComponent("AppIcon-Dark.png"))
try writePNG(iosTintedImage, to: iosAppIconURL.appendingPathComponent("AppIcon-Tinted.png"))

let rootCatalogContents: [String: Any] = [
    "info": [
        "author": "xcode",
        "version": 1
    ]
]

let iosContents: [String: Any] = [
    "images": [
        [
            "filename": "AppIcon.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024"
        ],
        [
            "appearances": [
                [
                    "appearance": "luminosity",
                    "value": "dark"
                ]
            ],
            "filename": "AppIcon-Dark.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024"
        ],
        [
            "appearances": [
                [
                    "appearance": "luminosity",
                    "value": "tinted"
                ]
            ],
            "filename": "AppIcon-Tinted.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024"
        ]
    ],
    "info": [
        "author": "xcode",
        "version": 1
    ]
]

try writeJSON(rootCatalogContents, to: iosAssetsURL.appendingPathComponent("Contents.json"))
try writeJSON(iosContents, to: iosAppIconURL.appendingPathComponent("Contents.json"))

// 2. watchOS Assets.xcassets
let watchAssetsURL = iosRootURL.appendingPathComponent("ThreeMustsWatch/Assets.xcassets")
let watchAppIconURL = watchAssetsURL.appendingPathComponent("AppIcon.appiconset")

let watchImage = renderIcon(
    size: 1024,
    logoSize: 700,
    background: pureBlack,
    multiplyBase: RGBColor(hex: 0xFFFFFF),
    topColor: clayDark,
    leftColor: indigoDark,
    rightColor: greenDark
)

try writePNG(watchImage, to: watchAppIconURL.appendingPathComponent("AppIcon-Watch.png"))

let watchContents: [String: Any] = [
    "images": [
        [
            "filename": "AppIcon-Watch.png",
            "idiom": "universal",
            "platform": "watchos",
            "size": "1024x1024"
        ]
    ],
    "info": [
        "author": "xcode",
        "version": 1
    ]
]

try writeJSON(rootCatalogContents, to: watchAssetsURL.appendingPathComponent("Contents.json"))
try writeJSON(watchContents, to: watchAppIconURL.appendingPathComponent("Contents.json"))

print("Generated iOS and watchOS AppIcon assets.")
