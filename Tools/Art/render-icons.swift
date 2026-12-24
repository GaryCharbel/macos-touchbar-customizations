// render-icons.swift: pixel art for Touchbar Customizations.
// Run from anywhere:  swift Tools/Art/render-icons.swift [outDir] [--previews <dir>] [--layouts <dir>]
//                or:  swift Tools/Art/render-icons.swift --task17 [assetsDir]   (menu-bar and app icons)
//   outDir          where the empty-row images go (default: the asset-catalog imageset
//                   App/Bundle/Assets.xcassets/Icons/empty-row-buddy.imageset)
//   --previews dir  also writes the other empty-row explorations (B, C), the switch states
//                   and the selection marker into dir (previews only; the app draws those)
//   --layouts dir   also writes the layout thumbnails, as imagesets, into dir. For the
//                   catalog: --layouts "App/Bundle/Assets.xcassets/Layout Styles"
// Deterministic: every image is drawn into an integer RGBA buffer from character grids,
// scaled by whole numbers only. No anti-aliasing, no resampling. The palette and the
// mascot body are the buddy v3 ones. Only AppKit and ImageIO; Silkscreen is not needed
// (none of this art has text). The menu-bar and app icons are the --task17 block below.
import AppKit
import ImageIO
import UniformTypeIdentifiers

// MARK: palette (buddy v3, unchanged)
let PAL: [Character: UInt32] = [
  "K": 0x140a2a, // outline
  "H": 0x5a3fb0, "h": 0x3a2780, // hood / shade
  "F": 0xb7a3ff, "f": 0x8c76e6, // face / face shade
  "C": 0xe8b23e, "c": 0xa8741f, // crown / crown shade
  "G": 0x2fd37f,               // gem
  "E": 0xff2e3a, "e": 0xff8a93, // eye red / glow
  "W": 0xffe3e6,               // eye highlight
  "T": 0xf4f0ff,               // teeth
  "M": 0x2a0c26, "P": 0xe07a9a, // mouth / tongue
  "Z": 0xbbaaf5,               // lavender (text)
]

// MARK: pixel canvas (top-left origin, 0xRRGGBBAA)
final class Canvas {
  let w: Int, h: Int
  var px: [UInt32]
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
  /// Source-over composite of another canvas (straight alpha).
  func blit(_ s: Canvas, _ ox: Int, _ oy: Int, scale k: Int = 1) {
    for y in 0..<s.h { for x in 0..<s.w {
      let p = s.px[y * s.w + x], a = p & 255; if a == 0 { continue }
      for yy in 0..<k { for xx in 0..<k {
        let tx = ox + x * k + xx, ty = oy + y * k + yy
        guard tx >= 0, ty >= 0, tx < w, ty < h else { continue }
        if a == 255 { px[ty * w + tx] = p; continue }
        let d = px[ty * w + tx], af = Double(a) / 255
        func ch(_ sh: UInt32) -> UInt32 {
          let sv: Double = Double((p >> sh) & 255), dv: Double = Double((d >> sh) & 255)
          let v: Double = sv * af + dv * (1 - af)
          return UInt32(v.rounded())
        }
        let r: UInt32 = ch(24) << 24, g: UInt32 = ch(16) << 16, b: UInt32 = ch(8) << 8
        px[ty * w + tx] = r | g | b | 0xff
      } }
    } }
  }
  func cgImage() -> CGImage {
    // Straight alpha in the buffer; premultiply for CoreGraphics.
    var bytes = [UInt8](); bytes.reserveCapacity(w * h * 4)
    for p in px {
      let a = p & 255
      func pm(_ v: UInt32) -> UInt8 { UInt8((v * a + 127) / 255) }
      bytes += [pm(p >> 24), pm((p >> 16) & 255), pm((p >> 8) & 255), UInt8(a)]
    }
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

// MARK: grids
typealias Grid = [[Character]]
func grid(_ rows: [String]) -> Grid {
  let g = rows.map { Array($0) }
  precondition(Set(g.map { $0.count }).count == 1, "ragged grid: \(rows)")
  return g
}
func blank(_ w: Int, _ h: Int) -> Grid { Array(repeating: Array(repeating: ".", count: w), count: h) }
func stamp(_ dst: inout Grid, _ src: Grid, _ ox: Int, _ oy: Int) {
  for (y, r) in src.enumerated() { for (x, ch) in r.enumerated() where ch != "." {
    let tx = ox + x, ty = oy + y
    if ty >= 0, ty < dst.count, tx >= 0, tx < dst[0].count { dst[ty][tx] = ch } } }
}
/// Paints a grid into a canvas: k×k device px per cell. `remap` swaps palette keys.
func paint(_ c: Canvas, _ g: Grid, _ ox: Int, _ oy: Int, _ k: Int, remap: [Character: Character] = [:], pal: [Character: UInt32] = PAL) {
  for (y, r) in g.enumerated() { for (x, ch0) in r.enumerated() {
    let ch = remap[ch0] ?? ch0
    if let col = pal[ch] { c.fill(ox + x * k, oy + y * k, k, k, col) } } }
}

// MARK: the mascot body (verbatim from render3.swift, rest pose and sleep pose)
let BW = 24, FH = 15
enum Eyes { case open, glow, sleep }
func body(eyes: Eyes = .open, sleepMouth: Bool = false) -> Grid {
  var g = blank(BW, FH)
  func inE(_ x: Int, _ y: Int, _ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double) -> Bool {
    let dx = (Double(x) + 0.5 - cx) / rx, dy = (Double(y) + 0.5 - cy) / ry; return dx * dx + dy * dy <= 1 }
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
  let crown = ["C..C..C..C", "CC.CC.CC.C", "CGCCGCCGCc", "KccccccccK"]
  for (r, row) in crown.enumerated() { for (i, ch) in row.enumerated() where ch != "." { put(2 + i, r + (i < 5 ? 1 : 0), ch) } }
  let lx = 5, rx = 14, ey = 8
  if eyes != .sleep { put(lx, ey - 1, "K"); put(lx + 1, ey - 1, "K"); put(lx + 2, ey, "K"); put(rx, ey, "K"); put(rx + 1, ey - 1, "K"); put(rx + 2, ey - 1, "K") }
  for bx in [lx, rx] {
    switch eyes {
    case .open, .glow:
      for dy in 0..<2 { for dx in 0..<3 { put(bx + dx, ey + 1 + dy, "E") } }; put(bx + 1, ey + 1, "W")
      if eyes == .glow { for dy in 1...2 { put(bx - 1, ey + dy, "e"); put(bx + 3, ey + dy, "e") } }
    case .sleep: for dx in 0..<3 { put(bx + dx, ey + 2, "K") }; put(bx - 1, ey + 1, "K")
    }
  }
  if sleepMouth { for x in 9...12 { put(x, 12, "M") } } else {
    for x in 6...15 { put(x, 11, "M") }; for x in 7...14 { put(x, 12, "M") }
    for x in stride(from: 6, through: 15, by: 2) { put(x, 11, "T") }
    put(7, 12, "T"); put(14, 12, "T"); put(10, 12, "P"); put(11, 12, "P")
  }
  return g
}

// ======================================================================
// MARK: menu-bar icon A + app icon A (--task17, added 2026-12-19).
// Paste after the mascot `body()` function of Tools/Art/render-icons.swift (it only needs
// Canvas, Grid, grid, blank, stamp, paint, body, PAL from above). Everything it adds is
// prefixed T17 so it cannot clash with other blocks.
//   swift Tools/Art/render-icons.swift --task17 [assetsDir]
//   assetsDir defaults to App/Bundle/Assets.xcassets (next to Tools/). It writes
//     <assetsDir>/Icons/menubar-icon.imageset/   menubar-A.png (18 px), menubar-A@2x.png (36 px), Contents.json
//     <assetsDir>/Icons/menubar-icon-{dark,light}[-pressed].imageset/  full-colour, intent original
//     <assetsDir>/AppIcon.appiconset/            icon_<n>x<n>[@2x].png (ten files), Contents.json
// Same pixels as the approved explorations: 1 cell = 1 pt on the 18x18 menu-bar grid,
// 32x32-cell app grid (cell = size/32), hand-drawn 16x16 grid at 16 px. No anti-aliasing.
// ======================================================================
let T17_AUTHOR = "generated-by Tools/Art/render-icons.swift"

// Menu-bar buddy head: template art, 18x18 cells, # = black (macOS tints it; alpha is the shape).
let T17_MENU: Grid = grid([
  "..................",
  ".#..#..#......##..",
  ".##.##.##....###..",
  ".#########..####..",
  ".#########.#####..",
  "..........######..",
  "..##############..",
  ".################.",
  ".################.",
  ".###..#####..####.",
  ".###...###...####.",
  ".################.",
  ".###.#.#.#.#.####.",
  ".####.......#####.",
  "..##############..",
  "...############...",
  "..................",
  "..................",
])
func t17MenuCanvas(_ k: Int) -> Canvas {
  let c = Canvas(18 * k, 18 * k)
  for (y, r) in T17_MENU.enumerated() { for (x, ch) in r.enumerated() where ch == "#" { c.fill(x * k, y * k, k, k, 0x000000) } }
  return c
}

// App icon A: the buddy on a hood-shade plate (26x26 cells at (3,3), stepped corners).
func t17Plate(_ size: Int, _ off: Int, _ ch: Character, corner: [Int]) -> Grid {
  var g = blank(size + 2 * off, size + 2 * off)
  for y in 0..<size { let inset = y < corner.count ? corner[y] : (size - 1 - y < corner.count ? corner[size - 1 - y] : 0)
    for x in inset..<(size - inset) { g[off + y][off + x] = ch } }
  return g
}
// 16 px mini mascot (12x10 cells), hand-drawn: crown, hood + peak, red eyes, teeth.
let T17_MINI: Grid = grid([
  "C.C.C...K...",
  "CGCGC..KhK..",
  "KccccKKHhhK.",
  "KHFFFFFFHhhK",
  "KFWEFFWEFFhK",
  "KFEEFFEEFFhK",
  "KFFFFFFFFFhK",
  "KFTMTMTTFFhK",
  ".KffffffffK.",
  "..KKKKKKKK..",
])
let T17_A32: Grid = { var g = t17Plate(26, 3, "p", corner: [5, 3, 2, 1, 1]); stamp(&g, body(), 4, 9); return g }()
let T17_A16: Grid = { var g = t17Plate(14, 1, "p", corner: [2, 1]); stamp(&g, T17_MINI, 2, 3); return g }()
func t17AppCanvas(_ size: Int) -> Canvas {
  var pal = PAL; pal["p"] = PAL["h"]!   // plate = hood shade
  let c = Canvas(size, size)
  if size == 16 { paint(c, T17_A16, 0, 0, 1, pal: pal) } else { paint(c, T17_A32, 0, 0, size / 32, pal: pal) }
  return c
}

func t17Write(_ c: Canvas, _ dir: String, _ name: String) {
  try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
  c.writePNG(dir + "/" + name)
}
func t17WriteText(_ s: String, _ dir: String, _ name: String) {
  try! s.write(toFile: dir + "/" + name, atomically: true, encoding: .utf8)
}


// ---- full-colour menu-bar variants (Gary's choice 2): same 18x18 silhouette, palette colours only.
// Dark bar: lavender rim (Z). Light bar: deep outline (K). "Pressed" stands in for the highlight
// macOS will not apply to a non-template image: dark-pressed swaps the rim to K (reads on the
// lighter highlight pad); light-pressed lifts the body one palette step (reads on the darker pad).
enum T17Bar { case dark, light }
func t17ColourGrid(_ bar: T17Bar, pressed: Bool) -> Grid {
  var g = blank(18, 18)
  func at(_ x: Int, _ y: Int) -> Bool { y >= 0 && y < 18 && x >= 0 && x < 18 && T17_MENU[y][x] == "#" }
  for y in 0..<18 { for x in 0..<18 where at(x, y) {
    var c: Character = "H"
    if x <= 9 && y <= 4 { // crown
      c = y <= 2 ? "C" : (y == 3 ? ([2, 5, 8].contains(x) ? "G" : "C") : "c")
    } else {
      if x >= 14 || y >= 14 { c = "h" }
      if y >= 8 && y <= 13 && x >= 3 && x <= 14 { c = y == 13 ? "f" : "F" }
    }
    g[y][x] = c
  } }
  // mouth (rows 11-13) and eyes (the holes of the template silhouette)
  for x in 4...12 { g[11][x] = "M" }
  for x in 4...12 { g[12][x] = x % 2 == 1 ? "T" : "M" }
  for x in 5...11 { g[13][x] = "M" }
  g[13][8] = "P"
  for (xs, y) in [([4, 5], 9), ([4, 5, 6], 10), ([11, 12], 9), ([10, 11, 12], 10)] { for x in xs { g[y][x] = "E" } }
  g[9][4] = "W"; g[9][11] = "W"
  if pressed && bar == .light { // lift the body one step
    let lift: [Character: Character] = ["H": "f", "h": "H", "F": "T", "f": "F"]
    for y in 0..<18 { for x in 0..<18 { if let m = lift[g[y][x]] { g[y][x] = m } } }
  }
  let rim: Character = (bar == .dark && !pressed) ? "Z" : "K"
  let f = g
  for y in 0..<18 { for x in 0..<18 where f[y][x] == "." {
    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
      let nx = x + dx, ny = y + dy
      if nx >= 0, ny >= 0, nx < 18, ny < 18, f[ny][nx] != "." { g[y][x] = rim; break } } } }
  return g
}
func t17ColourCanvas(_ bar: T17Bar, pressed: Bool, _ k: Int) -> Canvas {
  let c = Canvas(18 * k, 18 * k); paint(c, t17ColourGrid(bar, pressed: pressed), 0, 0, k, pal: PAL); return c
}
func t17ContentsJSON(_ base: String, intent: String) -> String {
  """
  {
    "images" : [
      {
        "filename" : "\(base).png",
        "idiom" : "universal",
        "scale" : "1x"
      },
      {
        "filename" : "\(base)@2x.png",
        "idiom" : "universal",
        "scale" : "2x"
      }
    ],
    "info" : {
      "author" : "\(T17_AUTHOR)",
      "version" : 1
    },
    "properties" : {
      "template-rendering-intent" : "\(intent)"
    }
  }

  """
}

func renderTask17Art(assets: String) {
  // ---- menu-bar icon: template image, 18 px and 36 px ------------------------------
  let mdir = assets + "/Icons/menubar-icon.imageset"
  t17Write(t17MenuCanvas(1), mdir, "menubar-A.png")
  t17Write(t17MenuCanvas(2), mdir, "menubar-A@2x.png")
  t17WriteText("""
  {
    "images" : [
      {
        "filename" : "menubar-A.png",
        "idiom" : "universal",
        "scale" : "1x"
      },
      {
        "filename" : "menubar-A@2x.png",
        "idiom" : "universal",
        "scale" : "2x"
      }
    ],
    "info" : {
      "author" : "\(T17_AUTHOR)",
      "version" : 1
    },
    "properties" : {
      "template-rendering-intent" : "template"
    }
  }

  """, mdir, "Contents.json")

  // ---- full-colour variants: menubar-icon-{dark,light}[-pressed].imageset, intent "original" ----
  for (bar, bn) in [(T17Bar.dark, "dark"), (T17Bar.light, "light")] {
    for pressed in [false, true] {
      let name = "menubar-icon-" + bn + (pressed ? "-pressed" : "")
      let d = assets + "/Icons/" + name + ".imageset", base = "menubar-" + bn + (pressed ? "-pressed" : "")
      t17Write(t17ColourCanvas(bar, pressed: pressed, 1), d, base + ".png")
      t17Write(t17ColourCanvas(bar, pressed: pressed, 2), d, base + "@2x.png")
      t17WriteText(t17ContentsJSON(base, intent: "original"), d, "Contents.json")
    }
  }

  // ---- app icon: 16, 32, 128, 256, 512 pt at 1x and 2x ------------------------------
  let adir = assets + "/AppIcon.appiconset"
  var entries = [String]()
  for s in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
      let name = "icon_\(s)x\(s)" + (scale == 2 ? "@2x" : "") + ".png"
      t17Write(t17AppCanvas(s * scale), adir, name)
      entries.append("""
          {
            "filename" : "\(name)",
            "idiom" : "mac",
            "scale" : "\(scale)x",
            "size" : "\(s)x\(s)"
          }
      """)
    }
  }
  t17WriteText("""
  {
    "images" : [
  \(entries.joined(separator: ",\n"))
    ],
    "info" : {
      "author" : "\(T17_AUTHOR)",
      "version" : 1
    }
  }

  """, adir, "Contents.json")
  print("wrote menubar-icon.imageset (template), 4 colour menubar imagesets and AppIcon.appiconset (10 PNGs) under", assets)
}

do { // `--task17 [assetsDir]`
  let a = Array(CommandLine.arguments.dropFirst())
  if let i = a.firstIndex(of: "--task17") {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let dir = (i + 1 < a.count && !a[i + 1].hasPrefix("--")) ? a[i + 1] : root.appendingPathComponent("App/Bundle/Assets.xcassets").path
    renderTask17Art(assets: dir); exit(0)
  }
}
// MARK: battery glyph preview (--battery <dir>): the pixel art only, 2 px per pt, on black.
// Mirrors App/Widgets/BuiltIn/Battery/BatteryGlyphs.swift (8 x 7 battery, 5 x 5 interior, 3 x 5 bolt).
// The numbers need Silkscreen, so the full views are rendered by BatteryGlyphsTests.
do {
  let a = Array(CommandLine.arguments.dropFirst())
  if let i = a.firstIndex(of: "--battery") {
    guard i + 1 < a.count else { fatalError("--battery needs a directory") }
    let bolt = ["..#", ".#.", "###", ".#.", "#.."]
    func battery(_ percent: Int) -> [String] {
      let cols = percent == 0 ? 0 : max(1, (percent * 5 + 50) / 100)
      let fill = String(repeating: "#", count: cols) + String(repeating: ".", count: 5 - cols)
      return ["#######.", "#" + fill + "#.", "#" + fill + "##", "#" + fill + "##", "#" + fill + "##", "#" + fill + "#.", "#######."]
    }
    let lav: UInt32 = 0xbbaaf5, red: UInt32 = 0xff2e3a
    // (percent, body colour, bolt colour)
    let states: [(Int, UInt32, UInt32?)] = [(64, lav, nil), (18, red, nil), (7, red, nil), (40, lav, red), (100, lav, lav), (64, lav, nil)]
    let cell = 4, pad = 8, slot = 12 * cell + 2 * pad
    let c = Canvas(states.count * slot, 60, 0x000000)
    for (n, st) in states.enumerated() {
      let x0 = n * slot + pad
      func draw(_ rows: [String], _ ox: Int, _ oy: Int, _ col: UInt32) {
        for (y, r) in rows.enumerated() { for (x, ch) in r.enumerated() where ch == "#" {
          c.fill(ox + x * cell, oy + y * cell, cell, cell, col) } }
      }
      draw(battery(st.0), x0 + 4 * cell, 60 - 16 - 7 * cell, st.1)
      if let b = st.2 { draw(bolt, x0, 60 - 16 - 6 * cell, b) }
    }
    try! FileManager.default.createDirectory(atPath: a[i + 1], withIntermediateDirectories: true)
    c.writePNG(a[i + 1] + "/battery-glyphs.png")
    print("wrote battery-glyphs.png"); exit(0)
  }
}
// ======================================================================
// END menu-bar and app icons (--task17)
// ======================================================================

let ZGLYPH = grid(["ZZZZ", "...Z", "..Z.", ".Z..", "ZZZZ"]), zGLYPH = grid(["ZZZ", "..Z", ".Z.", "ZZZ"])
let CROWN_BIG: Grid = { // 15×9 cells, level (the tilt broke the band at this size), centred in the 60 px row
  let rows = [
    "C......C......C",
    "CC....CCC....CC",
    "CCC..CCCCC..CCC",
    "CCCCCCCCCCCCCCc",
    "CGGCCCGGGCCCGGc",
    "CCCCCCCCCCCCCCc",
    "ccccccccccccccc",
    ".ccccccccccccc.",
  ]
  var g = blank(15, 9)
  for (y, r) in rows.enumerated() { for (x, ch) in r.enumerated() where ch != "." { g[y + 1][x] = ch } }
  return g
}()
struct RowOption { let id: String; let name: String; let g: Grid }
let ROW: [RowOption] = [
  RowOption(id: "A", name: "BUDDY, AWAKE", g: body()),
  RowOption(id: "B", name: "BUDDY, ASLEEP (NOTHING HERE YET)", g: {
    var g = blank(30, 15); stamp(&g, body(eyes: .sleep, sleepMouth: true), 0, 0)
    stamp(&g, ZGLYPH, 25, 0); stamp(&g, zGLYPH, 24, 8); return g }()),
  RowOption(id: "C", name: "CROWN ONLY", g: CROWN_BIG),
]
// MARK: output
let args = Array(CommandLine.arguments.dropFirst())
var outDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .appendingPathComponent("App/Bundle/Assets.xcassets/Icons/empty-row-buddy.imageset").path
var previewsDir: String?
var layoutsDir: String?
var i = 0
while i < args.count {
  if args[i] == "--previews" {
    guard i + 1 < args.count else { fatalError("--previews needs a directory") }
    previewsDir = args[i + 1]; i += 2
  } else if args[i] == "--layouts" {
    guard i + 1 < args.count else { fatalError("--layouts needs a directory") }
    layoutsDir = args[i + 1]; i += 2
  } else { outDir = args[i]; i += 1 }
}
func write(_ c: Canvas, _ dir: String, _ name: String) {
  try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
  c.writePNG(dir + "/" + name)
}

// The empty-row buddy (option A, Gary's pick): 1 cell = 2 pt = 4 device px at 2x.
// The 1x file is half of that, so 48x30 px and 96x60 px.
let DEV = 4
var written = 0
for r in ROW {
  let w = r.g[0].count, h = r.g.count
  let c2 = Canvas(w * DEV, h * DEV); paint(c2, r.g, 0, 0, DEV)
  let c1 = Canvas(w * 2, h * 2); paint(c1, r.g, 0, 0, 2)
  if r.id == "A" {
    write(c1, outDir, "emptyrow-A.png"); write(c2, outDir, "emptyrow-A@2x.png"); written += 2
  } else if let previewsDir {
    write(c1, previewsDir, "emptyrow-\(r.id).png"); write(c2, previewsDir, "emptyrow-\(r.id)@2x.png"); written += 2
  }
}

// MARK: layout thumbnails, selection marker, switch
// The marker in each Contents.json `info.author` says the picture comes from here, not from Pock.
let LAYOUT_AUTHOR = "generated-by Tools/Art/render-icons.swift"

/// Layout thumbnail: a picture of the Touch Bar (an image, not a container). Grid 80 x gh
/// cells, centred; `strip` adds the Control Strip block group after a divider.
func layoutThumb(strip: Bool, selected: Bool, gh: Int, cell: Int, w: Int, h: Int) -> Canvas {
  let gw = 80, c = Canvas(w, h)
  let ox = (w - gw * cell) / 2, oy = (h - gh * cell) / 2
  func cellFill(_ x: Int, _ y: Int, _ cw: Int, _ ch: Int, _ rgb: UInt32) { c.fill(ox + x * cell, oy + y * cell, cw * cell, ch * cell, rgb) }
  let track = PAL["h"]!, body = PAL["H"]!, lit = PAL["f"]!, rule = PAL["K"]!
  // track with a one-cell stepped corner
  cellFill(1, 0, gw - 2, gh, track); cellFill(0, 1, gw, gh - 2, track)
  let by = (gh - 5) / 2                                  // blocks are 5 cells tall, centred
  if strip {
    for i in 0..<6 { cellFill(3 + i * 8, by, 6, 5, (i == 1 && selected) ? lit : body) }
    cellFill(56, 1, 1, gh - 2, rule)                      // divider
    for i in 0..<3 { cellFill(60 + i * 6, by, 4, 5, selected ? lit : body) }
  } else {
    for i in 0..<9 { cellFill(5 + i * 8, by, 6, 5, (i == 1 && selected) ? lit : body) }
  }
  return c
}

func contentsJSON(_ base: String) -> String {
  """
  {
    "images" : [
      {
        "filename" : "\(base).png",
        "idiom" : "mac",
        "scale" : "1x"
      },
      {
        "filename" : "\(base)@2x.png",
        "idiom" : "mac",
        "scale" : "2x"
      }
    ],
    "info" : {
      "author" : "\(LAYOUT_AUTHOR)",
      "version" : 1
    }
  }

  """
}

// The ▸ selection marker: 3x5 font pixels, as `PixelMask.selectionMarker` in App/Look.
let MARKER_ROWS = ["X..", "XX.", "XXX", "XX.", "X.."]
func markerCanvas(devPerPixel k: Int, _ rgb: UInt32) -> Canvas {
  let c = Canvas(3 * k, 5 * k)
  for (y, r) in MARKER_ROWS.enumerated() { for (x, ch) in r.enumerated() where ch == "X" { c.fill(x * k, y * k, k, k, rgb) } }
  return c
}

// Switch, 14x6 cells of 2 pt (28x12 pt): the grids `PixelSwitch.Grids` holds.
// T track, K knob, k knob alt (disabled checker).
func switchGrid(on: Bool, pressed: Bool, disabled: Bool) -> [String] {
  let kw = pressed ? 6 : 4
  let kx = on ? 13 - kw : 1
  var rows = [String]()
  for y in 0..<6 {
    var r = ""
    for x in 0..<14 {
      let corner = (y == 0 || y == 5) && (x == 0 || x == 13)
      if corner { r += "."; continue }
      let inKnob = y >= 1 && y <= 4 && x >= kx && x < kx + kw
      if inKnob { r += (disabled && (x + y) % 2 == 1) ? "k" : "K" } else { r += "T" }
    }
    rows.append(r)
  }
  return rows
}
func switchCanvas(on: Bool, pressed: Bool, disabled: Bool, cell: Int) -> Canvas {
  let c = Canvas(14 * cell, 6 * cell)
  let track = (on && !disabled) ? PAL["H"]! : PAL["h"]!
  let knob: UInt32 = disabled ? PAL["f"]! : pressed ? PAL["Z"]! : (on ? PAL["T"]! : PAL["f"]!)
  for (y, r) in switchGrid(on: on, pressed: pressed, disabled: disabled).enumerated() {
    for (x, ch) in r.enumerated() {
      let col: UInt32? = ch == "T" ? track : ch == "K" ? knob : ch == "k" ? PAL["h"]! : nil
      if let col = col { c.fill(x * cell, y * cell, cell, cell, col) }
    }
  }
  return c
}

// Layout thumbnails at their native 160x22 pt: grid 80x11, a cell is 2 px at 1x, 4 px at 2x.
if let layoutsDir {
  for (name, strip) in [("layout-style-control-strip", true), ("layout-style-full-width", false)] {
    let dir = layoutsDir + "/\(name).imageset"
    write(layoutThumb(strip: strip, selected: true, gh: 11, cell: 2, w: 160, h: 22), dir, "\(name).png")
    write(layoutThumb(strip: strip, selected: true, gh: 11, cell: 4, w: 320, h: 44), dir, "\(name)@2x.png")
    try! contentsJSON(name).write(toFile: dir + "/Contents.json", atomically: true, encoding: .utf8)
    written += 2
  }
}
if let previewsDir {
  let states: [(String, Bool, Bool, Bool)] = [
    ("on", true, false, false), ("off", false, false, false),
    ("on-pressed", true, true, false), ("off-pressed", false, true, false),
    ("on-disabled", true, false, true), ("off-disabled", false, false, true)]
  for (n, on, pr, dis) in states {
    write(switchCanvas(on: on, pressed: pr, disabled: dis, cell: 4), previewsDir, "switch-\(n)@2x.png"); written += 1
  }
  write(markerCanvas(devPerPixel: 4, PAL["T"]!), previewsDir, "selection-marker-16pt@2x.png"); written += 1
}
print("wrote \(written) PNGs (with layouts)")
