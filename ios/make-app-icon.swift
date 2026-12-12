// Builds the 1024x1024 iOS app icon from the official RttR icon (s25client/extras/macosLauncher/icon.icns).
// iOS icons must not be transparent, so the emblem is placed on a dark background with a margin for the
// rounded corners.
// Usage (from the project folder): xcrun swift ios/make-app-icon.swift
import AppKit
import Foundation

let source = "s25client/extras/macosLauncher/icon.icns"
let target = "RttR/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
let size = 1024
let emblemSize = 860.0

// The icns contains up to 512x512, ask for the largest one
var emblemRect = NSRect(x: 0, y: 0, width: 512, height: 512)
guard let icon = NSImage(contentsOfFile: source),
      let emblem = icon.cgImage(forProposedRect: &emblemRect, context: nil, hints: nil)
else { fatalError("Cannot read \(source)") }

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                          space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("Cannot create context") }

// Dark brown gradient, like the wood of the game's menus
let colors = [CGColor(srgbRed: 0.30, green: 0.20, blue: 0.11, alpha: 1),
              CGColor(srgbRed: 0.12, green: 0.07, blue: 0.03, alpha: 1)] as CFArray
let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1])!
let center = CGPoint(x: size / 2, y: size / 2)
ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center,
                       endRadius: CGFloat(size) * 0.75, options: .drawsAfterEndLocation)

ctx.interpolationQuality = .high
let origin = (Double(size) - emblemSize) / 2
ctx.draw(emblem, in: CGRect(x: origin, y: origin, width: emblemSize, height: emblemSize))

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
guard let png = rep.representation(using: .png, properties: [:]) as NSData?, png.write(toFile: target, atomically: true)
else { fatalError("Cannot write \(target)") }
print("Wrote \(target)")
