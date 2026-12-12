// Splits the official RttR icon (s25client/extras/macosLauncher/icon.icns) into its three parts:
// the red "II", the golden "S" and the banner with the "R+R" lettering.
// The source is a flattened bitmap, so the parts are separated by colour and position. Where a part was
// hidden behind another one (the stems of the "II" behind the "S" and the banner) the missing area is
// rebuilt from the visible pixels.
// Usage (from the project folder): xcrun swift ios/split-app-icon.swift [output folder]
import AppKit
import Foundation

let source = "s25client/extras/macosLauncher/icon.icns"
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "branding/app-icon-layers"

// MARK: - Load (largest size of the icns, premultiplied RGBA)

var wanted = NSRect(x: 0, y: 0, width: 512, height: 512)
guard let icon = NSImage(contentsOfFile: source),
      let cg = icon.cgImage(forProposedRect: &wanted, context: nil, hints: nil)
else { fatalError("Cannot read \(source)") }
let W = cg.width, H = cg.height
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
var src = [UInt8](repeating: 0, count: W * H * 4)
src.withUnsafeMutableBytes { buf in
    let ctx = CGContext(data: buf.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                        space: colorSpace, bitmapInfo: bitmapInfo)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
}

@inline(__always) func idx(_ x: Int, _ y: Int) -> Int { (y * W + x) * 4 }

/// Straight (non-premultiplied) colour of a pixel as r, g, b in 0...255 and alpha
func straight(_ x: Int, _ y: Int) -> (r: Double, g: Double, b: Double, a: Int) {
    let i = idx(x, y)
    let a = Int(src[i + 3])
    if a == 0 { return (0, 0, 0, 0) }
    let f = 255.0 / Double(a)
    return (min(255, Double(src[i]) * f), min(255, Double(src[i + 1]) * f), min(255, Double(src[i + 2]) * f), a)
}

enum Part: UInt8 { case none = 0, stems, letterS, banner }

func hsv(_ r: Double, _ g: Double, _ b: Double) -> (h: Double, s: Double, v: Double) {
    let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
    var h = 0.0
    if d > 0 {
        if mx == r { h = 60 * ((g - b) / d).truncatingRemainder(dividingBy: 6) }
        else if mx == g { h = 60 * ((b - r) / d + 2) }
        else { h = 60 * ((r - g) / d + 4) }
    }
    if h < 0 { h += 360 }
    return (h, mx == 0 ? 0 : d / mx, mx / 255)
}

// MARK: - Banner rows (found at the centre column, where only the banner can be)

let midX = W / 2
var bannerTop = -1, bannerBottom = -1
for y in (H * 65 / 100)..<H {
    let a = straight(midX, y).a
    if a > 200 && bannerTop < 0 { bannerTop = y }
    if a > 128 && bannerTop >= 0 { bannerBottom = y }
}
guard bannerTop > 0, bannerBottom > bannerTop else { fatalError("Banner not found") }

// MARK: - Core classification

// First opaque row of the picture: the top edge of the upper serifs
var topRow0 = 0
while topRow0 < H && !(0..<W).contains(where: { straight($0, topRow0).a > 128 }) { topRow0 += 1 }

var label = [Part](repeating: .none, count: W * H)
var opaque = [Bool](repeating: false, count: W * H)
var dark = [Bool](repeating: false, count: W * H)
let sTop = 36, sBottom = bannerTop - 10 // the "S" lies between these rows
for y in 0..<H {
    for x in 0..<W {
        let p = straight(x, y)
        if p.a < 8 { continue }
        opaque[y * W + x] = true
        let c = hsv(p.r, p.g, p.b)
        dark[y * W + x] = c.v < 0.5
        if p.a < 200 { continue }
        // First pass: only the "S". The golden shading reaches into orange, so only real reds are excluded
        if y >= sTop && y <= sBottom {
            let isGold = c.s > 0.3 && c.h >= 15 && c.h < 75
            let isPale = c.s <= 0.3 && c.v > 0.6
            if isGold || isPale { label[y * W + x] = .letterS }
        }
    }
}

// Distance (in pixels) of every pixel to the "S"; used to tell the outline of the "S" from the shadow of a stem
let steps = [(1, 0), (-1, 0), (0, 1), (0, -1)]
let glowReach = 18 // the pale glow around the "S" reaches this far; the first 6 pixels go to the "S"
var sDist = [Int](repeating: Int.max, count: W * H)
var sQueue = [Int]()
for i in 0..<(W * H) where label[i] == .letterS { sDist[i] = 0; sQueue.append(i) }
var sHead = 0
while sHead < sQueue.count {
    let i = sQueue[sHead]; sHead += 1
    if sDist[i] >= glowReach { continue }
    let x = i % W, y = i / W
    for (dx, dy) in steps {
        let nx = x + dx, ny = y + dy
        if nx < 0 || ny < 0 || nx >= W || ny >= H { continue }
        let j = ny * W + nx
        if sDist[j] != Int.max { continue }
        sDist[j] = sDist[i] + 1
        sQueue.append(j)
    }
}

// Second pass: the stems and the banner. The rows above the banner only count real reds (the lower serifs
// below it fade to orange). Next to the "S" only the saturated body colour counts: the pink glow of the "S"
// is lighter and belongs to the "S".
for y in 0..<H {
    for x in 0..<W where label[y * W + x] == .none {
        let p = straight(x, y)
        if p.a < 200 { continue }
        let c = hsv(p.r, p.g, p.b)
        let belowBanner = y > bannerBottom
        let nearS = sDist[y * W + x] <= glowReach
        let isRed = c.s > (nearS ? 0.95 : 0.45) && c.v > 0.5 && (c.h > 335 || c.h < (belowBanner ? 32 : 15))
        // Between the serifs there is only the gap: nothing of the "II" can be there
        let inGap = y > topRow0 + 60 && y < bannerTop && x > 200 && x < 312
        if isRed && !inGap { label[y * W + x] = .stems; continue }
        if y >= bannerTop && y <= bannerBottom { label[y * W + x] = .banner }
    }
}

// Edge of each stem from the red pixels (median over the rows where the stem is fully visible)
func median(_ v: [Int]) -> Int { v.sorted()[v.count / 2] }
func stemRange(_ xs: Range<Int>) -> (Int, Int) {
    var lo = [Int](), hi = [Int]()
    for y in (topRow0 + 70)..<(bannerTop - 10) {
        let hit = xs.filter { label[y * W + $0] == .stems }
        if let a = hit.first, let b = hit.last { lo.append(a); hi.append(b) }
    }
    // The "S" hides the inner edge of a stem in many rows, so take the outermost typical values
    lo.sort(); hi.sort()
    return (lo[lo.count / 10], hi[hi.count * 9 / 10])
}
let shadowWidth = 14 // the soft shadow on the right side of each stem
let leftStem0 = stemRange(0..<midX), rightStem0 = stemRange(midX..<W)

// MARK: - Assign the remaining (dark edge, shadow and fringe) pixels
// Dark pixels beside a stem are its shadow, unless they hug the "S". Everything else goes to the nearest part.

for y in (topRow0 + 70)..<(bannerTop - 10) {
    for x in 0..<W where opaque[y * W + x] && label[y * W + x] == .none && dark[y * W + x] && sDist[y * W + x] > 2 {
        let nearLeft = x >= leftStem0.0 - 3 && x <= leftStem0.1 + shadowWidth
        let nearRight = x >= rightStem0.0 - 3 && x <= rightStem0.1 + shadowWidth
        if nearLeft || nearRight { label[y * W + x] = .stems }
    }
}

// The glow around the "S" belongs to the "S" (otherwise it leaves a ghost of the "S" in the stems).
// Further out the light pixels are dropped: they are rebuilt as part of the stems.
for y in sTop...sBottom {
    for x in 0..<W where opaque[y * W + x] && label[y * W + x] == .none && sDist[y * W + x] <= glowReach {
        if dark[y * W + x] { if sDist[y * W + x] <= 2 { label[y * W + x] = .letterS } }
        else if sDist[y * W + x] <= 6 { label[y * W + x] = .letterS }
        else { opaque[y * W + x] = false }
    }
}

var queue = [Int]()
for i in 0..<(W * H) where label[i] != .none { queue.append(i) }
var head = 0
while head < queue.count {
    let i = queue[head]; head += 1
    let x = i % W, y = i / W
    for (dx, dy) in steps {
        let nx = x + dx, ny = y + dy
        if nx < 0 || ny < 0 || nx >= W || ny >= H { continue }
        let j = ny * W + nx
        if !opaque[j] || label[j] != .none { continue }
        label[j] = label[i]
        queue.append(j)
    }
}

// MARK: - Layers

var layers: [Part: [UInt8]] = [:]
for part in [Part.stems, .letterS, .banner] {
    var out = [UInt8](repeating: 0, count: W * H * 4)
    for i in 0..<(W * H) where label[i] == part {
        for k in 0..<4 { out[i * 4 + k] = src[i * 4 + k] }
    }
    layers[part] = out
}

// MARK: - Rebuild the hidden parts of the "II"

var stems = layers[.stems]!
// The pale rim right above the banner is part of the banner edge: rebuild those rows as well
for y in (bannerTop - 5)..<bannerTop { for x in 0..<W { for k in 0..<4 { stems[idx(x, y) + k] = 0 } } }
func stemKnown(_ x: Int, _ y: Int) -> Bool { stems[idx(x, y) + 3] > 0 }

var topRow = H, bottomRow = 0
for y in 0..<H { for x in 0..<W where stemKnown(x, y) { topRow = min(topRow, y); bottomRow = max(bottomRow, y) } }
let mirror = topRow + bottomRow // y and (mirror - y) are symmetric around the middle of the "II"

// Stems including the soft shadow on their right side
let leftStem = (leftStem0.0, leftStem0.1 + shadowWidth), rightStem = (rightStem0.0, rightStem0.1 + shadowWidth)
let flareEnd = topRow + 60 // above this row the shape is the serif with its flare

// Which pixels belong to the complete "II"
var full = [Bool](repeating: false, count: W * H)
var fullAlpha = [UInt8](repeating: 0, count: W * H)
for y in topRow...bottomRow {
    for x in 0..<W {
        var a = stems[idx(x, y) + 3]
        if a == 0 {
            let my = mirror - y
            // lower serif: mirror of the upper serif
            if y > mirror - flareEnd, my >= 0, my < flareEnd { a = stems[idx(x, my) + 3] }
            if a == 0, y >= flareEnd, y <= mirror - flareEnd {
                if (x >= leftStem.0 && x <= leftStem.1) || (x >= rightStem.0 && x <= rightStem.1) { a = 255 }
            }
        }
        if a > 0 { full[y * W + x] = true; fullAlpha[y * W + x] = a }
    }
}

// Colour of hidden pixels: linear interpolation along the column between the nearest visible pixels
let before = stems
var shadowColumn = [Bool](repeating: false, count: W)
for stem in [leftStem0, rightStem0] { for x in (stem.1 + 1)...(stem.1 + shadowWidth) { shadowColumn[x] = true } }
for x in 0..<W {
    for y in topRow...bottomRow where full[y * W + x] && before[idx(x, y) + 3] == 0 {
        // In the body of a stem only bright red pixels are anchors (dark ones are shadow or outline and would
        // stain the gradient); in a shadow column the dark pixels are the colour to continue
        func anchor(_ yy: Int) -> Bool {
            let i = idx(x, yy)
            if shadowColumn[x] { return before[i + 3] > 0 }
            if before[i + 3] < 250 { return false }
            let hi = Int(max(before[i], before[i + 1], before[i + 2])), lo = Int(min(before[i], before[i + 1], before[i + 2]))
            return hi > 170 && Double(hi - lo) / Double(hi) > 0.9
        }
        var up = y - 1; while up >= topRow && !anchor(up) { up -= 1 }
        var down = y + 1; while down <= bottomRow && !anchor(down) { down += 1 }
        let hasUp = up >= topRow, hasDown = down <= bottomRow
        if !hasUp && !hasDown { continue }
        // Shadow columns interpolate the alpha too (the shadow is soft); the body is opaque
        for k in 0..<4 {
            var v: Double
            if hasUp && hasDown {
                let t = Double(y - up) / Double(down - up)
                v = Double(before[idx(x, up) + k]) * (1 - t) + Double(before[idx(x, down) + k]) * t
            } else {
                v = Double(before[idx(x, hasUp ? up : down) + k])
            }
            if k == 3 && !shadowColumn[x] { v = Double(fullAlpha[y * W + x]) }
            else if k < 3 && !shadowColumn[x] { v = v * Double(fullAlpha[y * W + x]) / 255 }
            stems[idx(x, y) + k] = UInt8(min(255, max(0, v)))
        }
    }
}
layers[.stems] = stems

// MARK: - Write PNGs

func write(_ pixels: [UInt8], _ name: String) {
    var px = pixels
    let out: CGImage = px.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data: buf.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                            space: colorSpace, bitmapInfo: bitmapInfo)!
        return ctx.makeImage()!
    }
    let rep = NSBitmapImageRep(cgImage: out)
    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}

try! FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
write(layers[.stems]!, "II")
write(layers[.letterS]!, "S")
write(layers[.banner]!, "Banner")

// Check: all three layers stacked (bottom to top) must look like the original
var stacked = [UInt8](repeating: 0, count: W * H * 4)
for part in [Part.stems, .banner, .letterS] {
    let l = layers[part]!
    for i in 0..<(W * H) {
        let a = Int(l[i * 4 + 3])
        if a == 0 { continue }
        for k in 0..<4 { stacked[i * 4 + k] = UInt8(min(255, Int(l[i * 4 + k]) + Int(stacked[i * 4 + k]) * (255 - a) / 255)) }
    }
}
write(stacked, "_stacked-check")
print("banner rows \(bannerTop)...\(bannerBottom), II rows \(topRow)...\(bottomRow), stems \(leftStem) \(rightStem)")
