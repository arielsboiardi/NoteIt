// Renders the Note it (注) app icon. Only the "hanko" style is used; the others were drafts.
// swiftc -O apple/Config/render-icon.swift -o /tmp/render-icon
// for s in 16 32 64 128 256 512 1024; do /tmp/render-icon hanko apple/NoteIt/Workspace/Assets.xcassets/AppIcon.appiconset/mac-$s.png $s mac; done
// /tmp/render-icon hanko apple/NoteIt/Workspace/Assets.xcassets/AppIcon.appiconset/ios-1024.png 1024 ios

import AppKit
import CoreText

// usage: render <style> <out.png> <size> <mac|ios>
let a = CommandLine.arguments
let style = a[1], out = a[2], px = CGFloat(Double(a[3])!), mac = a[4] == "mac"
let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(px), height: Int(px), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: (mac ? CGImageAlphaInfo.premultipliedLast : CGImageAlphaInfo.noneSkipLast).rawValue)!
ctx.scaleBy(x: px / S, y: px / S)
ctx.interpolationQuality = .high
func rgb(_ h: UInt32, _ al: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat((h>>16)&255)/255, green: CGFloat((h>>8)&255)/255, blue: CGFloat(h&255)/255, alpha: al) }

// Body: macOS 824 squircle with shadow; iOS full bleed (system masks it)
let body = mac ? CGRect(x: 100, y: 100, width: 824, height: 824) : CGRect(x: 0, y: 0, width: S, height: S)
let radius: CGFloat = mac ? 185 : 0
let bodyPath = CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil)

func glyphPath(_ text: String, font: String, size: CGFloat) -> (CGPath, CGRect) {
  let f = CTFontCreateWithName(font as CFString, size, nil)
  let str = NSAttributedString(string: text, attributes: [.font: f])
  let line = CTLineCreateWithAttributedString(str)
  let runs = CTLineGetGlyphRuns(line) as! [CTRun]
  let p = CGMutablePath()
  for run in runs {
    let n = CTRunGetGlyphCount(run)
    var g = [CGGlyph](repeating: 0, count: n); var pos = [CGPoint](repeating: .zero, count: n)
    CTRunGetGlyphs(run, CFRange(location: 0, length: n), &g); CTRunGetPositions(run, CFRange(location: 0, length: n), &pos)
    for i in 0..<n { if let gp = CTFontCreatePathForGlyph(f, g[i], nil) { p.addPath(gp, transform: CGAffineTransform(translationX: pos[i].x, y: pos[i].y)) } }
  }
  return (p, p.boundingBoxOfPath)
}
// Draw glyph centred on (cx, cy) with optical height h
func drawGlyph(_ text: String, font: String, height h: CGFloat, center c: CGPoint, color: CGColor, rotate: CGFloat = 0) {
  let (p, bb) = glyphPath(text, font: font, size: 1000)
  let k = h / bb.height
  var t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: rotate).scaledBy(x: k, y: k).translatedBy(x: -bb.midX, y: -bb.midY)
  let tp = p.copy(using: &t)!
  ctx.addPath(tp); ctx.setFillColor(color); ctx.fillPath()
}
func linear(_ c1: CGColor, _ c2: CGColor, in r: CGRect) {
  let g = CGGradient(colorsSpace: cs, colors: [c1, c2] as CFArray, locations: [0, 1])!
  ctx.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
}

if mac {
  ctx.saveGState()
  ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.30))
  ctx.addPath(bodyPath); ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillPath()
  ctx.restoreGState()
}
ctx.saveGState(); ctx.addPath(bodyPath); ctx.clip()
let C = CGPoint(x: body.midX, y: body.midY)

switch style {
case "postit":
  // The tile is a yellow sticky note; ink kanji; vermilion seal dot
  linear(rgb(0xFFE36E), rgb(0xFFC93C), in: body)
  // highlighter swipe behind the lower part of the kanji
  ctx.saveGState()
  ctx.translateBy(x: C.x, y: C.y - 150); ctx.rotate(by: -0.05)
  let hl = CGPath(roundedRect: CGRect(x: -300, y: -46, width: 600, height: 92), cornerWidth: 30, cornerHeight: 30, transform: nil)
  ctx.addPath(hl); ctx.setFillColor(rgb(0xFF7A45, 0.55)); ctx.fillPath()
  ctx.restoreGState()
  drawGlyph("注", font: "Klee-Demibold", height: 520, center: CGPoint(x: C.x, y: C.y + 10), color: rgb(0x2A2118))
  // peeling corner
  let f: CGFloat = 150
  let corner = CGMutablePath()
  corner.move(to: CGPoint(x: body.maxX - f, y: body.minY)); corner.addLine(to: CGPoint(x: body.maxX, y: body.minY + f)); corner.addLine(to: CGPoint(x: body.maxX, y: body.minY)); corner.closeSubpath()
  ctx.addPath(corner); ctx.setFillColor(mac ? rgb(0x000000, 0) : rgb(0xE9B52E)); ctx.setBlendMode(.copy); ctx.fillPath(); ctx.setBlendMode(.normal)
  let flap = CGMutablePath()
  flap.move(to: CGPoint(x: body.maxX - f, y: body.minY)); flap.addLine(to: CGPoint(x: body.maxX, y: body.minY + f)); flap.addLine(to: CGPoint(x: body.maxX - f + 18, y: body.minY + f - 18)); flap.closeSubpath()
  ctx.saveGState(); ctx.setShadow(offset: CGSize(width: -6, height: 6), blur: 16, color: rgb(0x7A5200, 0.35))
  ctx.addPath(flap); ctx.setFillColor(rgb(0xFFEFA8)); ctx.fillPath(); ctx.restoreGState()
case "hanko":
  linear(rgb(0xFBF6EC), rgb(0xEFE6D4), in: body)
  // faint ruled lines like a notebook
  ctx.setStrokeColor(rgb(0x9DB4D3, 0.35)); ctx.setLineWidth(5)
  if px > 64 { for i in stride(from: body.minY + 130, to: body.maxY - 60, by: 92) { ctx.move(to: CGPoint(x: body.minX, y: i)); ctx.addLine(to: CGPoint(x: body.maxX, y: i)); ctx.strokePath() } }
  let small = px <= 64; let rot: CGFloat = small ? 0 : -0.07; let h: CGFloat = small ? 330 : 250
  ctx.saveGState(); ctx.translateBy(x: C.x, y: C.y); ctx.rotate(by: rot)
  let seal = CGPath(roundedRect: CGRect(x: -h, y: -h, width: 2*h, height: 2*h), cornerWidth: h*0.26, cornerHeight: h*0.26, transform: nil)
  ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: rgb(0x6B1A0E, 0.25))
  ctx.addPath(seal); ctx.setFillColor(rgb(0xD8412F)); ctx.fillPath()
  ctx.restoreGState()
  drawGlyph("注", font: small ? "HiraginoSans-W7" : "HiraMinProN-W6", height: h * 1.44, center: C, color: rgb(0xFBF6EC), rotate: rot)
default: // "ink"
  linear(rgb(0x24304A), rgb(0x141B2B), in: body)
  ctx.saveGState(); ctx.translateBy(x: C.x, y: C.y - 120); ctx.rotate(by: -0.04)
  let hl = CGPath(roundedRect: CGRect(x: -300, y: -60, width: 600, height: 120), cornerWidth: 20, cornerHeight: 20, transform: nil)
  ctx.addPath(hl); ctx.setFillColor(rgb(0xFFD23F, 0.9)); ctx.fillPath(); ctx.restoreGState()
  drawGlyph("注", font: "HiraMinProN-W6", height: 520, center: C, color: rgb(0xF7F3EA))
}
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
