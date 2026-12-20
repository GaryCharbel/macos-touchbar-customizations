// render-buddy.swift: buddy sprite sheet v3 for Touchbar Customizations.
// Run from anywhere:  swift Tools/Art/render-buddy.swift [--out <dir>] [--previews <dir>]
//   --out       atlas + JSON folder (default: <repo>/App/Bundle/Buddy)
//   --previews  also write the review sheet, zoom, true-size mock-ups and GIF there
//               (without it only the atlas and the JSON are written)
// Lives in <repo>/Tools/Art/; fonts come from <repo>/ThirdParty/silkscreen/.
// Deterministic: everything is drawn into an integer RGBA buffer; text is
// Silkscreen rasterised at 8 px (1 font pixel = 1 device pixel, no AA) and
// scaled by whole numbers. Nothing is ever resampled.
import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: palette (v2, unchanged)
let PAL: [Character: UInt32] = [
  "K": 0x140a2a, // outline
  "H": 0x5a3fb0, "h": 0x3a2780, // hood / shade
  "F": 0xb7a3ff, "f": 0x8c76e6, // face / face shade
  "C": 0xe8b23e, "c": 0xa8741f, // crown / crown shade
  "G": 0x2fd37f,               // gem
  "E": 0xff2e3a, "e": 0xff8a93, // eye red / glow
  "W": 0xffe3e6,               // eye highlight
  "T": 0xf4f0ff,               // teeth, sparkle
  "M": 0x2a0c26, "P": 0xe07a9a, // mouth / tongue
  "Z": 0xbbaaf5,               // lavender (text, z, notes)
]
let BG_SHEET: UInt32 = 0x0c0718

// MARK: pixel canvas (top-left origin)
final class Canvas {
  let w: Int, h: Int
  var px: [UInt32] // 0xRRGGBBAA
  init(_ w: Int, _ h: Int, _ bg: UInt32? = nil) {
    self.w = w; self.h = h
    px = Array(repeating: bg.map { ($0 << 8) | 0xff } ?? 0, count: w * h)
  }
  func fill(_ x: Int, _ y: Int, _ fw: Int, _ fh: Int, _ rgb: UInt32) {
    let c = (rgb << 8) | 0xff
    let y0 = max(0, y), y1 = min(h, y + fh), x0 = max(0, x), x1 = min(w, x + fw)
    guard y0 < y1, x0 < x1 else { return }
    for yy in y0..<y1 { for xx in x0..<x1 { px[yy * w + xx] = c } }
  }
  func cgImage() -> CGImage {
    var bytes = [UInt8](); bytes.reserveCapacity(w * h * 4)
    for p in px { bytes += [UInt8(p >> 24), UInt8((p >> 16) & 255), UInt8((p >> 8) & 255), UInt8(p & 255)] }
    let prov = CGDataProvider(data: Data(bytes) as CFData)!
    return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                   space: CGColorSpace(name: CGColorSpace.sRGB)!,
                   bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                   provider: prov, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
  }
  func writePNG(_ path: String) {
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, cgImage(), nil)
    precondition(CGImageDestinationFinalize(d), "PNG write failed: \(path)")
  }
}

// MARK: Silkscreen pixel text
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
func loadFont(_ name: String) -> CTFont {
  let u = here.appendingPathComponent("../../ThirdParty/silkscreen/\(name)")
  guard let prov = CGDataProvider(url: u as CFURL), let cg = CGFont(prov) else { fatalError("missing font \(u.path)") }
  return CTFontCreateWithGraphicsFont(cg, 8, nil, nil) // 8 px: one font pixel per pixel
}
let SILK = loadFont("Silkscreen-Regular.ttf"), SILK_B = loadFont("Silkscreen-Bold.ttf")
/// Returns the glyph mask, trimmed to cap-top..baseline (5 rows for caps/digits).
func textMask(_ s: String, _ font: CTFont) -> (w: Int, h: Int, on: [Bool]) {
  let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor.white]))
  let mw = Int(ceil(CTLineGetTypographicBounds(line, nil, nil, nil))) + 2, mh = 12
  let ctx = CGContext(data: nil, width: mw, height: mh, bitsPerComponent: 8, bytesPerRow: mw * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.setShouldAntialias(false); ctx.setAllowsFontSmoothing(false); ctx.setShouldSmoothFonts(false)
  ctx.textPosition = CGPoint(x: 0, y: 3); CTLineDraw(line, ctx)
  let p = ctx.data!.assumingMemoryBound(to: UInt8.self)
  var on = [Bool](repeating: false, count: mw * mh), maxX = 0
  for y in 0..<mh { for x in 0..<mw where p[y * mw * 4 + x * 4 + 3] >= 128 { on[y * mw + x] = true; maxX = max(maxX, x) } }
  // baseline at y=3 from bottom → row mh-4 top-down; caps are 5 rows tall above it.
  let top = mh - 4 - 4, rows = 5
  var out = [Bool](repeating: false, count: (maxX + 1) * rows)
  for y in 0..<rows { for x in 0...maxX { out[y * (maxX + 1) + x] = on[(top + y) * mw + x] } }
  return (maxX + 1, rows, out)
}
/// Draws text with its cap top at (x, y); every font pixel becomes a k×k block.
@discardableResult
func pixelText(_ c: Canvas, _ s: String, _ x: Int, _ y: Int, _ k: Int, _ rgb: UInt32, bold: Bool = false) -> Int {
  let m = textMask(s, bold ? SILK_B : SILK)
  for yy in 0..<m.h { for xx in 0..<m.w where m.on[yy * m.w + xx] { c.fill(x + xx * k, y + yy * k, k, k, rgb) } }
  return m.w * k
}
func textWidth(_ s: String, _ k: Int, bold: Bool = false) -> Int { textMask(s, bold ? SILK_B : SILK).w * k }

// MARK: sprite
// Frame cell: 30×15 logical px. Buddy body uses columns 0-23; columns 24-29 hold
// effects (notes, z, sparkle) so the item width never changes between moods.
let BW = 24, FW = 30, FH = 15
typealias Grid = [[Character]]

enum Eyes { case open, glow, slit, shut, sleep }
enum Mouth { case grin, wide, zip, small }
struct Pose { var eyes: Eyes; var mouth: Mouth; var brows = true }

func body(_ pose: Pose) -> Grid {
  var g = Array(repeating: Array(repeating: Character("."), count: BW), count: FH)
  func inE(_ x: Int, _ y: Int, _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Bool {
    let dx = (Double(x) + 0.5 - cx) / rx, dy = (Double(y) + 0.5 - cy) / ry; return dx * dx + dy * dy <= 1 }
  // hood + peak curling up/back to the right (v2 shapes)
  for y in 0..<FH { for x in 0..<BW where inE(x, y, 11.5, 9.6, 11.2, 5.6) || inE(x, y, 18.2, 4.2, 3.0, 3.2) || inE(x, y, 20.2, 2.6, 1.5, 1.5) { g[y][x] = "H" } }
  for y in 0..<FH { for x in 0..<BW where g[y][x] == "H" && (x >= 18 || y >= FH - 2) { g[y][x] = "h" } }
  for y in 0..<FH { for x in 0..<BW where inE(x, y, 10.6, 10.3, 7.9, 3.9) { g[y][x] = y >= 13 ? "f" : "F" } }
  var o = g
  for y in 0..<FH { for x in 0..<BW where g[y][x] != "." {
    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
      let nx = x + dx, ny = y + dy
      if nx < 0 || ny < 0 || nx >= BW || ny >= FH || g[ny][nx] == "." { o[y][x] = "K"; break } } } }
  g = o
  func put(_ x: Int, _ y: Int, _ c: Character) { if x >= 0, x < BW, y >= 0, y < FH { g[y][x] = c } }
  // crown, tilted like the mascot's: left half one pixel lower than the right
  let crown = ["C..C..C..C", "CC.CC.CC.C", "CGCCGCCGCc", "KccccccccK"]
  for (r, row) in crown.enumerated() { for (i, ch) in row.enumerated() where ch != "." { put(2 + i, r + (i < 5 ? 1 : 0), ch) } }
  // brows (angry, inner ends low) and eyes
  let lx = 5, rx = 14, ey = 8
  func brows() { put(lx, ey - 1, "K"); put(lx + 1, ey - 1, "K"); put(lx + 2, ey, "K"); put(rx, ey, "K"); put(rx + 1, ey - 1, "K"); put(rx + 2, ey - 1, "K") }
  if pose.brows { brows() }
  for bx in [lx, rx] {
    switch pose.eyes {
    case .open, .glow:
      for dy in 0..<2 { for dx in 0..<3 { put(bx + dx, ey + 1 + dy, "E") } }; put(bx + 1, ey + 1, "W")
      if pose.eyes == .glow { for dy in 1...2 { put(bx - 1, ey + dy, "e"); put(bx + 3, ey + dy, "e") } }
    case .slit: for dx in 0..<3 { put(bx + dx, ey + 2, "E") }
    case .shut: for dx in 0..<3 { put(bx + dx, ey + 2, "K") }
    case .sleep: for dx in 0..<3 { put(bx + dx, ey + 2, "K") }; put(bx - 1, ey + 1, "K")
    }
  }
  switch pose.mouth {
  case .small: for x in 9...12 { put(x, 12, "M") }
  case .zip: for x in 7...14 { put(x, 12, "K") }; for x in [8, 10, 12] { put(x, 11, "T") }
  case .grin, .wide:
    for x in 6...15 { put(x, 11, "M") }; for x in 7...14 { put(x, 12, "M") }
    for x in stride(from: 6, through: 15, by: 2) { put(x, 11, "T") } // teeth
    put(7, 12, "T"); put(14, 12, "T")                                // long corner fangs
    put(10, 12, "P"); put(11, 12, "P")
    if pose.mouth == .wide { for x in 8...13 { put(x, 13, "M") }; put(10, 13, "P"); put(11, 13, "P") }
  }
  return g
}
/// Breathing/bounce: drop hood row 5 (between crown and face). Top moves down
/// one logical pixel (2 pt), the bottom stays put: no clipping, no blank rows.
func squash(_ g: Grid) -> Grid {
  var r = g; r.remove(at: 5); r.insert(Array(repeating: ".", count: BW), at: 0); return r
}

// effect glyphs, drawn in columns 24-29
let GLYPH: [String: [String]] = [
  "note":  [".ZZ", ".Z.", "ZZ.", "ZZ."],
  "z":     ["ZZZ", "..Z", ".Z.", "ZZZ"],
  "Z":     ["ZZZZ", "...Z", "..Z.", ".Z..", "ZZZZ"],
  "spark": [".T.", "TTT", ".T."],
]
struct FX { let glyph: String; let x: Int; let y: Int }

struct Frame { let pose: Pose; let squash: Bool; let fx: [FX]; let ms: Int }
struct MoodDef { let name: String; let frames: [Frame]; let loop: Bool; let reduceMotion: (mood: String, frame: Int); let note: String; var trigger: String? = nil; var restFrame: Int? = nil }

let rest = Pose(eyes: .open, mouth: .grin)
let MOODS: [MoodDef] = [
  MoodDef(name: "idle", frames: [
    Frame(pose: rest, squash: false, fx: [], ms: 1200),
    Frame(pose: rest, squash: true, fx: [], ms: 800),
  ], loop: true, reduceMotion: ("idle", 0), note: "Breathing bob, 1 logical px (2 pt). Default state."),
  MoodDef(name: "blink", frames: [
    Frame(pose: Pose(eyes: .slit, mouth: .grin), squash: false, fx: [], ms: 60),
    Frame(pose: Pose(eyes: .shut, mouth: .grin), squash: false, fx: [], ms: 90),
    Frame(pose: Pose(eyes: .slit, mouth: .grin), squash: false, fx: [], ms: 60),
  ], loop: false, reduceMotion: ("idle", 0), note: "One-shot, inserted into idle every 4-7 s (random, seeded). Skipped under Reduce Motion."),
  MoodDef(name: "music", frames: [
    Frame(pose: Pose(eyes: .glow, mouth: .wide), squash: true,  fx: [FX(glyph: "note", x: 24, y: 9)], ms: 120),
    Frame(pose: Pose(eyes: .glow, mouth: .wide), squash: false, fx: [FX(glyph: "note", x: 25, y: 5)], ms: 160),
    Frame(pose: Pose(eyes: .glow, mouth: .wide), squash: true,  fx: [FX(glyph: "note", x: 26, y: 1), FX(glyph: "note", x: 24, y: 10)], ms: 120),
    Frame(pose: Pose(eyes: .glow, mouth: .wide), squash: false, fx: [FX(glyph: "note", x: 25, y: 6)], ms: 0),
  ], loop: false, reduceMotion: ("music", 1), note: "One-shot hop (frames 0-2) on each track change, then hold restFrame 3 (listening) while audio plays. No loop.", trigger: "trackChange", restFrame: 3),
  MoodDef(name: "muted", frames: [
    Frame(pose: Pose(eyes: .open, mouth: .zip), squash: false, fx: [], ms: 0),
  ], loop: false, reduceMotion: ("muted", 0), note: "Static. Zipped mouth, no glow."),
  MoodDef(name: "sleep", frames: [
    Frame(pose: Pose(eyes: .sleep, mouth: .small, brows: false), squash: false, fx: [FX(glyph: "z", x: 24, y: 8)], ms: 800),
    Frame(pose: Pose(eyes: .sleep, mouth: .small, brows: false), squash: true,  fx: [FX(glyph: "z", x: 25, y: 4)], ms: 800),
    Frame(pose: Pose(eyes: .sleep, mouth: .small, brows: false), squash: true,  fx: [FX(glyph: "Z", x: 25, y: 0), FX(glyph: "z", x: 24, y: 10)], ms: 800),
  ], loop: true, reduceMotion: ("sleep", 0), note: "Slow breathing, z drifts up and grows."),
  MoodDef(name: "happy", frames: [
    Frame(pose: Pose(eyes: .glow, mouth: .wide), squash: true,  fx: [], ms: 120),
    Frame(pose: Pose(eyes: .glow, mouth: .wide), squash: false, fx: [FX(glyph: "spark", x: 25, y: 1)], ms: 240),
    Frame(pose: Pose(eyes: .glow, mouth: .wide), squash: false, fx: [FX(glyph: "spark", x: 26, y: 0), FX(glyph: "spark", x: 24, y: 5)], ms: 400),
  ], loop: false, reduceMotion: ("happy", 2), note: "One-shot hop (e.g. a launch or track change), then back to idle."),
]

func render(_ f: Frame) -> Grid {
  var b = body(f.pose); if f.squash { b = squash(b) }
  var g = b.map { $0 + Array(repeating: Character("."), count: FW - BW) }
  for fx in f.fx { for (r, row) in GLYPH[fx.glyph]!.enumerated() { for (i, ch) in row.enumerated() where ch != "." {
    let x = fx.x + i, y = fx.y + r; if x >= 0, x < FW, y >= 0, y < FH { g[y][x] = ch } } } }
  return g
}
func draw(_ c: Canvas, _ g: Grid, _ ox: Int, _ oy: Int, _ s: Int) {
  for y in 0..<FH { for x in 0..<FW { if let col = PAL[g[y][x]] { c.fill(ox + x * s, oy + y * s, s, s, col) } } }
}

// MARK: outputs
func argValue(_ flag: String) -> String? {
  let a = CommandLine.arguments
  guard let i = a.firstIndex(of: flag), i + 1 < a.count else { return nil }
  return a[i + 1]
}
let outDir = argValue("--out") ?? here.appendingPathComponent("../../App/Bundle/Buddy").standardized.path
let previewDir = argValue("--previews")
try! FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
if let p = previewDir { try! FileManager.default.createDirectory(atPath: p, withIntermediateDirectories: true) }
func out(_ n: String) -> String { outDir + "/" + n }
func pout(_ n: String) -> String { (previewDir ?? outDir) + "/" + n }
let DEV = 4 // device px per logical px on the Touch Bar (2 pt, the 2× grid)

// 1. runtime atlas: 1 px per logical px, transparent, rows = moods, cols = frames
let maxFrames = MOODS.map { $0.frames.count }.max()!
let atlas = Canvas(FW * maxFrames, FH * MOODS.count)
for (r, m) in MOODS.enumerated() { for (i, f) in m.frames.enumerated() { draw(atlas, render(f), i * FW, r * FH, 1) } }
atlas.writePNG(out("buddy-atlas-v3.png"))

// 2. JSON (key-sorted, stable)
var moodsJSON: [[String: Any]] = []
for (r, m) in MOODS.enumerated() {
  var d: [String: Any] = [
    "name": m.name, "loop": m.loop, "note": m.note,
    "reduceMotion": ["mood": m.reduceMotion.mood, "frame": m.reduceMotion.frame],
    "frames": m.frames.enumerated().map { (i, f) -> [String: Any] in
      ["index": i, "durationMs": f.ms, "rect": ["x": i * FW, "y": r * FH, "w": FW, "h": FH]] },
  ]
  if let t = m.trigger { d["trigger"] = t }
  if let r = m.restFrame { d["restFrame"] = r }
  moodsJSON.append(d)
}
let json: [String: Any] = [
  "version": 3, "image": "buddy-atlas-v3.png", "frameSize": ["w": FW, "h": FH],
  "units": "rects in atlas pixels; 1 atlas pixel = 1 logical pixel = 2 pt (4 device px on the Touch Bar)",
  "drawSizePt": ["w": FW * 2, "h": FH * 2], "interpolation": "none",
  "palette": PAL.keys.sorted().map { k in ["key": String(k), "hex": String(format: "#%06x", PAL[k]!)] },
  "moods": moodsJSON,
]
try! JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: out("buddy-sheet-v3.json")))

if previewDir != nil {
// 3. labelled sheet for review: 8 px per logical px, frame indices + ms, true-size strip below
do {
  let S = 8, cw = FW * S, ch = FH * S, gap = 24, labelW = 150, top = 40
  let rowH = ch + 44
  let trueStripY = top + MOODS.count * rowH + 30
  let W = labelW + maxFrames * (cw + gap) + gap
  let stepX = FW * DEV + 8, perRow = (W - 32) / stepX, total = MOODS.reduce(0) { $0 + $1.frames.count }
  let stripRows = (total + perRow - 1) / perRow, H = trueStripY + 22 + stripRows * (FH * DEV + 12) + 12
  let c = Canvas(W, H, BG_SHEET)
  pixelText(c, "BUDDY V3  -  30X15 LOGICAL PX PER FRAME  -  8X PREVIEW", 16, 14, 2, PAL["Z"]!)
  for (r, m) in MOODS.enumerated() {
    let y = top + r * rowH
    pixelText(c, m.name.uppercased(), 16, y + 20 + ch / 2 - 6, 3, PAL["Z"]!)
    for (i, f) in m.frames.enumerated() {
      let x = labelW + i * (cw + gap)
      draw(c, render(f), x, y + 18, S)
      let rm = (m.reduceMotion.mood == m.name && m.reduceMotion.frame == i) ? "  RM" : ""
      let isRest = m.restFrame == i
      pixelText(c, "#\(i)  \(isRest ? "REST" : f.ms == 0 ? "STATIC" : "\(f.ms)MS")\(rm)", x, y + 4, 2, i == 0 ? PAL["T"]! : PAL["Z"]!)
    }
  }
  pixelText(c, "TRUE SIZE (4 DEVICE PX PER LOGICAL PX, 60 PX TALL):", 16, trueStripY, 2, PAL["Z"]!)
  var n = 0
  for m in MOODS { for f in m.frames {
    draw(c, render(f), 16 + (n % perRow) * stepX, trueStripY + 22 + (n / perRow) * (FH * DEV + 12), DEV); n += 1 } }
  c.writePNG(pout("buddy-sheet-v3.png"))
}

// 4. Touch Bar mock-ups at true size: 2170×60, black
func touchBar(_ mood: Int, _ frame: Int, _ name: String) {
  let c = Canvas(2170, 60, 0x000000)
  pixelText(c, "ESC", 24, 20, 4, PAL["Z"]!)                       // caps 20 px tall, centred
  draw(c, render(MOODS[mood].frames[frame]), 120, 0, DEV)            // 120×60
  let clockK = 6, clockY = 15                                        // caps 30 px tall, centred
  let secK = 4, cx = 2170 - 24 - textWidth(":02", secK) - 8 - textWidth("20:28", clockK, bold: true)
  let w = pixelText(c, "20:28", cx, clockY, clockK, PAL["T"]!, bold: true)
  pixelText(c, ":02", cx + w + 8, clockY + 10, secK, PAL["E"]!, bold: true) // live seconds in red, baseline-aligned
  c.writePNG(pout(name))
}
touchBar(0, 0, "touchbar-v3-actual-size.png")
touchBar(2, 0, "touchbar-v3-actual-size-music.png")

// 5. 4× nearest-neighbour zoom of the true-size buddy (16 device px per logical px)
do {
  let z = DEV * 4, gap = 32
  let c = Canvas(MOODS.count * (FW * z + gap) + gap, FH * z + 2 * gap, BG_SHEET)
  for (i, m) in MOODS.enumerated() { draw(c, render(m.frames[0]), gap + i * (FW * z + gap), gap, z) }
  c.writePNG(pout("buddy-v3-zoom4x.png"))
}

// 6. animated GIF: all moods side by side on one 12 s timeline (10 ms ticks, merged)
do {
  let S = 6, cw = FW * S, ch = FH * S, gap = 20, lab = 26
  let W = MOODS.count * (cw + gap) + gap, H = ch + lab + gap * 2
  let idle = MOODS[0]
  func frameAt(_ m: MoodDef, _ t: Int) -> Frame {
    func cycle(_ fs: [Frame], _ t: Int) -> Frame? {
      var acc = 0; for f in fs { acc += f.ms; if t < acc { return f } }; return nil }
    func loopIn(_ fs: [Frame], _ t: Int) -> Frame { let tot = fs.reduce(0) { $0 + $1.ms }; return cycle(fs, t % tot)! }
    switch m.name {
    case "muted": return m.frames[0]
    case "blink": // idle with a blink at 1.4 s in each 3 s
      let tt = t % 3000; if tt >= 1400, let f = cycle(m.frames, tt - 1400) { return f }; return loopIn(idle.frames, tt)
    case "music": // track change every 3 s: one hop, then hold the listening frame
      let hop = Array(m.frames.prefix(m.restFrame!))
      if let f = cycle(hop, t % 3000) { return f }; return m.frames[m.restFrame!]
    case "happy": // hop, then idle until 2 s
      let tt = t % 2000; if let f = cycle(m.frames, tt) { return f }; return idle.frames[0]
    default: return loopIn(m.frames, t)
    }
  }
  let total = 12000, tick = 10
  var shots: [(Canvas, Int)] = [], lastKey = ""
  for t in stride(from: 0, to: total, by: tick) {
    let fs = MOODS.map { frameAt($0, t) }
    let key = fs.map { "\($0.pose)\($0.squash)\($0.fx.map { "\($0.glyph)\($0.x)\($0.y)" })" }.joined(separator: "|")
    if key == lastKey { shots[shots.count - 1].1 += tick; continue }
    lastKey = key
    let c = Canvas(W, H, BG_SHEET)
    for (i, m) in MOODS.enumerated() {
      let x = gap + i * (cw + gap)
      pixelText(c, m.name.uppercased(), x, gap / 2, 2, PAL["Z"]!)
      draw(c, render(fs[i]), x, gap / 2 + lab, S)
    }
    shots.append((c, tick))
  }
  let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: pout("moods-v3.gif")) as CFURL, UTType.gif.identifier as CFString, shots.count, nil)!
  CGImageDestinationSetProperties(d, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
  for (c, ms) in shots {
    CGImageDestinationAddImage(d, c.cgImage(), [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: Double(ms) / 1000.0, kCGImagePropertyGIFUnclampedDelayTime: Double(ms) / 1000.0]] as CFDictionary)
  }
  precondition(CGImageDestinationFinalize(d), "GIF write failed")
  print("gif frames:", shots.count)
}
}
print("wrote to", outDir + (previewDir.map { " and previews to " + $0 } ?? ""))
