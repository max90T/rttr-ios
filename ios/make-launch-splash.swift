// Extracts the four launch-screen layers (seamless leather background, logo + banner,
// village strip, and settler + URL footer) from branding/splash@2x.png into
// RttR/Assets.xcassets/LaunchSplash*.imageset.
// Usage (from the project folder): xcrun swift ios/make-launch-splash.swift
import AppKit
import CoreGraphics
import Foundation

struct RGBAImage {
    let width: Int
    let height: Int
    var pixels: [UInt8] // Non-premultiplied RGBA

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        self.pixels = [UInt8](repeating: 0, count: width * height * 4)
    }

    init?(path: String) {
        guard let nsImg = NSImage(contentsOfFile: path),
              let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        self.width = cg.width
        self.height = cg.height
        self.pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(
            data: &pixels, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    }

    func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let cx = max(0, min(width - 1, x))
        let cy = max(0, min(height - 1, y))
        let i = (cy * width + cx) * 4
        return (Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2]))
    }

    mutating func setRGBA(_ x: Int, _ y: Int, _ r: Double, _ g: Double, _ b: Double, _ a: Double) {
        let i = (y * width + x) * 4
        pixels[i]     = UInt8(max(0, min(255, r.rounded())))
        pixels[i + 1] = UInt8(max(0, min(255, g.rounded())))
        pixels[i + 2] = UInt8(max(0, min(255, b.rounded())))
        pixels[i + 3] = UInt8(max(0, min(255, a.rounded())))
    }

    func savePNG(_ path: String) {
        var premul = [UInt8](repeating: 0, count: pixels.count)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255.0
            premul[i]     = UInt8(max(0, min(255, (Double(pixels[i]) * a).rounded())))
            premul[i + 1] = UInt8(max(0, min(255, (Double(pixels[i + 1]) * a).rounded())))
            premul[i + 2] = UInt8(max(0, min(255, (Double(pixels[i + 2]) * a).rounded())))
            premul[i + 3] = pixels[i + 3]
        }
        guard let provider = CGDataProvider(data: Data(premul) as CFData),
              let cg = CGImage(
                  width: width, height: height,
                  bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
              ) else { fatalError("Failed to create CGImage for \(path)") }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            fatalError("Failed to encode PNG for \(path)")
        }
        try! data.write(to: URL(fileURLWithPath: path))
    }
}

func writeUniversalImageset(dir: String, filename: String, image: RGBAImage) {
    try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    image.savePNG("\(dir)/\(filename)")
    let json = """
    {
      "images" : [
        {
          "idiom" : "universal",
          "scale" : "1x"
        },
        {
          "filename" : "\(filename)",
          "idiom" : "universal",
          "scale" : "2x"
        },
        {
          "idiom" : "universal",
          "scale" : "3x"
        }
      ],
      "info" : {
        "author" : "xcode",
        "version" : 1
      }
    }
    """
    try! (json + "\n").write(toFile: "\(dir)/Contents.json", atomically: true, encoding: .utf8)
}

func distanceToMask(_ mask: [Bool], w: Int, h: Int, maxDist: Int) -> [Int] {
    var dist = [Int](repeating: maxDist + 1, count: w * h)
    var queue = [Int]()
    queue.reserveCapacity(w * h / 4)
    for i in 0..<(w * h) where mask[i] {
        dist[i] = 0
        queue.append(i)
    }
    var head = 0
    while head < queue.count {
        let idx = queue[head]; head += 1
        let d = dist[idx]
        if d >= maxDist { continue }
        let x = idx % w, y = idx / w
        if x > 0 && dist[idx - 1] > d + 1 { dist[idx - 1] = d + 1; queue.append(idx - 1) }
        if x + 1 < w && dist[idx + 1] > d + 1 { dist[idx + 1] = d + 1; queue.append(idx + 1) }
        if y > 0 && dist[idx - w] > d + 1 { dist[idx - w] = d + 1; queue.append(idx - w) }
        if y + 1 < h && dist[idx + w] > d + 1 { dist[idx + w] = d + 1; queue.append(idx + w) }
    }
    return dist
}

func filterSmallComponents(_ mask: inout [Bool], w: Int, h: Int, minSize: Int) {
    var visited = [Bool](repeating: false, count: w * h)
    for start in 0..<(w * h) where mask[start] && !visited[start] {
        var comp = [start]
        visited[start] = true
        var head = 0
        while head < comp.count {
            let idx = comp[head]; head += 1
            let x = idx % w, y = idx / w
            for dy in -1...1 {
                for dx in -1...1 {
                    let nx = x + dx, ny = y + dy
                    if nx >= 0 && nx < w && ny >= 0 && ny < h {
                        let nb = ny * w + nx
                        if mask[nb] && !visited[nb] {
                            visited[nb] = true
                            comp.append(nb)
                        }
                    }
                }
            }
        }
        if comp.count < minSize {
            for idx in comp { mask[idx] = false }
        }
    }
}

let sourcePath = "branding/splash@2x.png"
guard let src = RGBAImage(path: sourcePath) else {
    fatalError("Cannot read \(sourcePath)")
}

// 1. Seamless leather background (1600x1600)
func buildSeamlessBg(width: Int, height: Int) -> RGBAImage {
    let pw = 220, ph = 560
    let ox = 16, oy = 60
    var patch = [(Double, Double, Double)](repeating: (0, 0, 0), count: pw * ph)
    var detrend = [(Double, Double, Double)](repeating: (0, 0, 0), count: pw * ph)
    for y in 0..<ph {
        for x in 0..<pw {
            patch[y * pw + x] = src.rgb(ox + x, oy + y)
        }
    }
    let rad = 18
    for y in 0..<ph {
        for x in 0..<pw {
            var sr = 0.0, sg = 0.0, sb = 0.0, cnt = 0.0
            let y0 = max(0, y - rad), y1 = min(ph - 1, y + rad)
            let x0 = max(0, x - rad), x1 = min(pw - 1, x + rad)
            for yy in stride(from: y0, through: y1, by: 2) {
                for xx in stride(from: x0, through: x1, by: 2) {
                    let c = patch[yy * pw + xx]
                    sr += c.0; sg += c.1; sb += c.2; cnt += 1.0
                }
            }
            let p = patch[y * pw + x]
            detrend[y * pw + x] = (p.0 - sr / cnt, p.1 - sg / cnt, p.2 - sb / cnt)
        }
    }

    let tw = 192, th = 192, blend = 28
    var tile = [(Double, Double, Double)](repeating: (0, 0, 0), count: tw * th)
    for y in 0..<th {
        for x in 0..<tw {
            let c0 = detrend[y * pw + x]
            let c1 = detrend[y * pw + (x + tw < pw ? x + tw : x)]
            let c2 = detrend[(y + th < ph ? y + th : y) * pw + x]
            let c3 = detrend[(y + th < ph ? y + th : y) * pw + (x + tw < pw ? x + tw : x)]
            let wx = x < blend ? 0.5 * (1.0 - cos(.pi * Double(x) / Double(blend))) : 1.0
            let wy = y < blend ? 0.5 * (1.0 - cos(.pi * Double(y) / Double(blend))) : 1.0
            let top = (c1.0 * (1 - wx) + c0.0 * wx, c1.1 * (1 - wx) + c0.1 * wx, c1.2 * (1 - wx) + c0.2 * wx)
            let bot = (c3.0 * (1 - wx) + c2.0 * wx, c3.1 * (1 - wx) + c2.1 * wx, c3.2 * (1 - wx) + c2.2 * wx)
            tile[y * tw + x] = (bot.0 * (1 - wy) + top.0 * wy, bot.1 * (1 - wy) + top.1 * wy, bot.2 * (1 - wy) + top.2 * wy)
        }
    }

    var bg = RGBAImage(width: width, height: height)
    for y in 0..<height {
        let ny = (Double(y) / Double(height - 1)) * 2.0 - 1.0
        for x in 0..<width {
            let nx = (Double(x) / Double(width - 1)) * 2.0 - 1.0
            let r2 = min(1.3, nx * nx * 0.6 + ny * ny * 0.5)
            let t = max(0.0, 1.0 - r2 * 0.75)
            let g = tile[(y % th) * tw + (x % tw)]
            bg.setRGBA(x, y, 64.0 + 26.0 * t + g.0, 27.0 + 15.0 * t + g.1, 5.8 + 2.8 * t + g.2, 255.0)
        }
    }
    return bg
}

func localLeather(_ sx: Int, _ sy: Int) -> (Double, Double, Double) {
    let nx = (Double(sx) - 800.0) / 800.0
    let ny = (Double(sy) - 340.0) / 500.0
    let r2 = min(1.5, nx * nx * 0.8 + ny * ny * 0.5)
    let t = max(0.0, 1.0 - r2 * 0.65)
    return (72.0 + 36.0 * t, 33.0 + 20.0 * t, 7.0 + 3.5 * t)
}

// 2. Logo + yellow banner (x=236..1364, y=38..664 -> 1128x626)
func extractLogo() -> RGBAImage {
    let x0 = 236, y0 = 38, w = 1128, h = 626
    var out = RGBAImage(width: w, height: h)
    var isFg = [Bool](repeating: false, count: w * h)

    for dy in 0..<h {
        let sy = y0 + dy
        for dx in 0..<w {
            let sx = x0 + dx
            let (r, g, b) = src.rgb(sx, sy)
            // Pure center leather only reaches r <= 154, g <= 80, b <= 16
            let isBright = (r > 162.0) || (g > 86.0) || (b > 22.0)
            let isRedOutline = (r > 92.0) && (g / max(1.0, r) < 0.35) && (b < 24.0)
            if isBright || isRedOutline {
                isFg[dy * w + dx] = true
            }
        }
    }
    filterSmallComponents(&isFg, w: w, h: h, minSize: 12)

    // Keep black text inside the yellow banner opaque
    for dy in 0..<h {
        let sy = y0 + dy
        if sy >= 494 && sy <= 646 {
            var minX = w, maxX = -1
            for dx in 0..<w where isFg[dy * w + dx] {
                if dx < minX { minX = dx }
                if dx > maxX { maxX = dx }
            }
            if maxX > minX + 150 {
                for dx in minX...maxX { isFg[dy * w + dx] = true }
            }
        }
    }

    let dist = distanceToMask(isFg, w: w, h: h, maxDist: 20)
    for dy in 0..<h {
        let sy = y0 + dy
        for dx in 0..<w {
            let sx = x0 + dx
            let idx = dy * w + dx
            let (r, g, b) = src.rgb(sx, sy)
            if isFg[idx] {
                out.setRGBA(dx, dy, r, g, b, 255.0)
            } else if dist[idx] <= 18 {
                let bg = localLeather(sx, sy)
                let ratio = (r + g + b) / max(1.0, bg.0 + bg.1 + bg.2)
                let shadow = max(0.0, min(1.0, (0.86 - ratio) / 0.68))
                let radialFade = dist[idx] <= 10 ? 1.0 : max(0.0, 1.0 - Double(dist[idx] - 10) / 8.0)
                let a = shadow * radialFade * 255.0
                if dist[idx] == 1 && r > g * 2.2 && r > 55.0 {
                    out.setRGBA(dx, dy, r, g * 0.5, b * 0.5, max(a, 140.0))
                } else {
                    out.setRGBA(dx, dy, 0, 0, 0, dist[idx] == 1 ? max(a, 90.0) : a)
                }
            } else {
                out.setRGBA(dx, dy, 0, 0, 0, 0)
            }
        }
    }
    return out
}

// 3. Village strip (x=0..1600, y=694..966 -> 1600x272)
func extractVillage() -> RGBAImage {
    let y0 = 694, w = 1600, h = 272
    var out = RGBAImage(width: w, height: h)
    for dy in 0..<h {
        let sy = y0 + dy
        var alpha = 255.0
        if sy < 714 {
            let t = Double(sy - 694) / 20.0
            alpha = t * t * (3.0 - 2.0 * t) * 255.0
        } else if sy > 940 {
            let t = Double(966 - sy) / 26.0
            alpha = t * t * (3.0 - 2.0 * t) * 255.0
        }
        for x in 0..<w {
            let (r, g, b) = src.rgb(x, sy)
            if sy < 714 || sy > 940 {
                let f = alpha / 255.0
                out.setRGBA(x, dy, r * f, g * f, b * f, alpha)
            } else {
                out.setRGBA(x, dy, r, g, b, 255.0)
            }
        }
    }
    return out
}

// 4. Footer: blue settler + gold line + www.siedler25.org (x=280..1370, y=1006..1188 -> 1090x182)
func extractFooter() -> RGBAImage {
    let x0 = 280, y0 = 1006, w = 1090, h = 182
    var out = RGBAImage(width: w, height: h)
    var isFg = [Bool](repeating: false, count: w * h)

    for dy in 0..<h {
        let sy = y0 + dy
        for dx in 0..<w {
            let sx = x0 + dx
            let (r, g, b) = src.rgb(sx, sy)
            let inSettlerBox = (sx >= 796 && sx <= 858 && sy >= 1010 && sy <= 1097)
            let isGoldLine = (sx >= 285 && sx <= 1365 && sy >= 1096 && sy <= 1099)
            let isBright = (r > 118.0) || (g > 60.0) || (b > 17.0)
            let isRedOutline = (r > 88.0) && (g / max(1.0, r) < 0.34) && (b < 22.0)

            if isGoldLine {
                isFg[dy * w + dx] = true
            } else if inSettlerBox && (b > 17.0 || r > 112.0 || g > 55.0 || (r + g + b) < 55.0) {
                isFg[dy * w + dx] = true
            } else if !inSettlerBox && sy > 1105 && (isBright || isRedOutline) {
                isFg[dy * w + dx] = true
            }
        }
    }
    filterSmallComponents(&isFg, w: w, h: h, minSize: 6)

    let dist = distanceToMask(isFg, w: w, h: h, maxDist: 14)
    for dy in 0..<h {
        let sy = y0 + dy
        for dx in 0..<w {
            let idx = dy * w + dx
            let (r, g, b) = src.rgb(x0 + dx, sy)
            if isFg[idx] {
                out.setRGBA(dx, dy, r, g, b, 255.0)
            } else if dist[idx] <= 12 {
                let bgLum = 68.0 + 29.0 + 6.2
                let lum = r + g + b
                let shadow = max(0.0, min(1.0, (0.85 - lum / bgLum) / 0.65))
                let radialFade = dist[idx] <= 6 ? 1.0 : max(0.0, 1.0 - Double(dist[idx] - 6) / 6.0)
                let a = shadow * radialFade * 255.0
                if dist[idx] == 1 && sy > 1105 && r > g * 2.2 && r > 50.0 {
                    out.setRGBA(dx, dy, r, g * 0.5, b * 0.5, max(a, 120.0))
                } else {
                    out.setRGBA(dx, dy, 0, 0, 0, a)
                }
            } else {
                out.setRGBA(dx, dy, 0, 0, 0, 0)
            }
        }
    }
    return out
}

let assets = "RttR/Assets.xcassets"
writeUniversalImageset(dir: "\(assets)/LaunchSplashBg.imageset", filename: "splash-bg@2x.png", image: buildSeamlessBg(width: 1600, height: 1600))
writeUniversalImageset(dir: "\(assets)/LaunchSplashLogo.imageset", filename: "splash-logo@2x.png", image: extractLogo())
writeUniversalImageset(dir: "\(assets)/LaunchSplashVillage.imageset", filename: "splash-village@2x.png", image: extractVillage())
writeUniversalImageset(dir: "\(assets)/LaunchSplashFooter.imageset", filename: "splash-footer@2x.png", image: extractFooter())
print("Generated LaunchSplash{Bg,Logo,Village,Footer}.imageset")
