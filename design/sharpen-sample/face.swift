// The picture of Settings > Reader > Sharpen pages: two eyes of a manga face,
// drawn here, so it belongs to Kuchie. Both eyes are the same, so one half can
// be compared with the other. Writes it clear, and as a small soft scan.
// swiftc -O face.swift -o /tmp/face && /tmp/face ../../assets/reader
import AppKit
import CoreImage

let W: CGFloat = 440, H: CGFloat = 200
typealias P = CGPoint
func p(_ x: CGFloat, _ y: CGFloat) -> P { P(x: x, y: y) }

func draw(_ g: CGContext) {
  let ink = CGColor(gray: 0.06, alpha: 1), paper = CGColor(gray: 1, alpha: 1)
  /// A pen stroke along a curve that thins out towards its ends.
  func pen(_ a: P, _ b: P, _ c: P, _ d: P, _ w: CGFloat, from: CGFloat = 0.1, to: CGFloat = 0.1, _ color: CGColor? = nil) {
    var l: [P] = [], r: [P] = []
    for i in 0...48 {
      let t = CGFloat(i) / 48, u = 1 - t
      let x = u*u*u*a.x + 3*u*u*t*b.x + 3*u*t*t*c.x + t*t*t*d.x, y = u*u*u*a.y + 3*u*u*t*b.y + 3*u*t*t*c.y + t*t*t*d.y
      let dx = u*u*(b.x-a.x) + 2*u*t*(c.x-b.x) + t*t*(d.x-c.x), dy = u*u*(b.y-a.y) + 2*u*t*(c.y-b.y) + t*t*(d.y-c.y)
      let n = max(hypot(dx, dy), 0.001), k = w / 2 * max(pow(sin(.pi * t), 0.7), t < 0.5 ? from : to)
      l.append(p(x - dy/n*k, y + dx/n*k)); r.append(p(x + dy/n*k, y - dx/n*k))
    }
    g.setFillColor(color ?? ink); g.beginPath(); g.addLines(between: l + r.reversed()); g.closePath(); g.fillPath()
  }
  g.setFillColor(paper); g.fill(CGRect(x: 0, y: 0, width: W, height: H))
  // Hair behind the face, then the face, the same on both sides of x = 334.5.
  g.setFillColor(ink); g.fill(CGRect(x: 0, y: 0, width: 900, height: H))
  let face = CGMutablePath(); face.move(to: p(247, -5)); face.addCurve(to: p(252, 128), control1: p(240, 50), control2: p(242, 100)); face.addCurve(to: p(334.5, 226), control1: p(262, 172), control2: p(300, 214))
  face.addCurve(to: p(417, 128), control1: p(369, 214), control2: p(407, 172)); face.addCurve(to: p(422, -5), control1: p(427, 100), control2: p(429, 50)); face.closeSubpath()
  g.setFillColor(paper); g.addPath(face); g.fillPath()
  for x in [CGFloat(0), 4.5, 9] { for m in [CGFloat(-1), 1] { let c = 334.5 + m * (93 + x); pen(p(c, 40 + x * 2), p(c + m * 3, 80), p(c, 120), p(c - m * 2, 168 - x), 1.6, paper) } }

  func eye(_ cx: CGFloat, _ cy: CGFloat, _ m: CGFloat) {
    func e(_ x: CGFloat, _ y: CGFloat) -> P { p(cx + x * m, cy + y) }
    g.saveGState()
    // The iris under the upper lid.
    g.beginPath(); g.move(to: e(-32, 8)); g.addCurve(to: e(34, 6), control1: e(-20, -30), control2: e(20, -32)); g.addLine(to: e(34, 40)); g.addLine(to: e(-32, 40)); g.closePath(); g.clip()
    let iris = CGRect(x: cx - 19, y: cy - 24, width: 38, height: 52)
    g.saveGState(); g.addEllipse(in: iris); g.clip()
    let shade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceGray(), colors: [CGColor(gray: 0.12, alpha: 1), CGColor(gray: 0.45, alpha: 1), CGColor(gray: 0.93, alpha: 1)] as CFArray, locations: [0, 0.5, 1])!
    g.drawLinearGradient(shade, start: p(cx, iris.minY), end: p(cx, iris.maxY), options: [])
    for i in 0...16 { let a = CGFloat(i) / 16 * .pi, c = cos(a), s = sin(a); let i0 = p(cx + c * 9, cy + 2 + s * 13), i1 = p(cx + c * 18, cy + 2 + s * 24); pen(i0, i0, i1, i1, 1.5, from: 0.9, to: 0.3) }
    g.restoreGState()
    g.setStrokeColor(ink); g.setLineWidth(2.6); g.strokeEllipse(in: iris.insetBy(dx: 1, dy: 1))
    g.setFillColor(ink); g.fillEllipse(in: CGRect(x: cx - 8, y: cy - 11, width: 16, height: 24))
    g.setFillColor(paper); g.fillEllipse(in: CGRect(x: cx - 14, y: cy - 17, width: 12, height: 15)); g.fillEllipse(in: CGRect(x: cx + 6, y: cy + 9, width: 6, height: 7))
    g.restoreGState()
    pen(e(-34, 11), e(-22, -29), e(18, -33), e(37, 5), 8.5, from: 0.25, to: 0.55)
    for (x, y, dx, dy) in [(CGFloat(33), CGFloat(-2), CGFloat(13), CGFloat(-5)), (29, -10, 13, -9), (22, -17, 11, -11)] { pen(e(x, y), e(x + dx * 0.5, y + dy * 0.2), e(x + dx * 0.8, y + dy * 0.6), e(x + dx, y + dy), 3.4, from: 1, to: 0.05) }
    pen(e(-24, -25), e(-10, -36), e(14, -36), e(27, -25), 1.7)
    pen(e(-15, 30), e(-4, 34), e(12, 33), e(25, 24), 2.2)
    for x in [CGFloat(10), 17, 23] { pen(e(x, 30.5 - (x - 10) * 0.45), e(x + 1, 33), e(x + 2, 35), e(x + 4, 37 - (x - 10) * 0.4), 1.4, from: 1, to: 0.05) }
    // A blush.
    for i in 0..<4 { let x = -6 + CGFloat(i) * 7; pen(e(x + 4, 42), e(x + 2, 46), e(x + 1, 49), e(x - 2, 53), 1.5) }
  }
  eye(281, 104, -1); eye(388, 104, 1)
  // Nose and mouth.
  pen(p(334, 146), p(337, 150), p(335, 153), p(330, 153), 2.2)
  pen(p(318, 178), p(328, 184), p(342, 184), p(352, 177), 2.8)

  // Bangs, with light on them.
  let locks: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(228, 262, 246, 92), (252, 292, 262, 62), (282, 326, 312, 98), (312, 352, 330, 116), (342, 386, 352, 84), (376, 418, 402, 60), (406, 450, 436, 96)]
  for (a, b, tx, ty) in locks {
    g.setFillColor(ink); g.beginPath(); g.move(to: p(a, -5)); g.addCurve(to: p(tx, ty), control1: p(a + 2, ty * 0.4), control2: p(tx - 8, ty * 0.75)); g.addCurve(to: p(b, -5), control1: p(tx + 4, ty * 0.6), control2: p(b - 2, ty * 0.35)); g.closePath(); g.fillPath()
    for k in 0..<3 { let f = 0.3 + CGFloat(k) * 0.2, x = a + (b - a) * f; pen(p(x, 2 + CGFloat(k) * 3), p(x, ty * 0.3), p(x + (tx - x) * 0.4, ty * 0.5), p(x + (tx - x) * 0.7, ty * (0.72 - CGFloat(k) * 0.06)), 1.5, paper) }
  }
  // Brows show through the hair.
  pen(p(250, 66), p(262, 54), p(288, 52), p(306, 60), 4.2); pen(p(362, 60), p(380, 52), p(404, 54), p(418, 66), 4.2)

}

// The part shown: both eyes, 200 x 90.
let part = CGRect(x: 234.5, y: 56, width: 200, height: 90)
func picture(_ scale: CGFloat) -> CGImage {
  let g = CGContext(data: nil, width: Int(part.width * scale), height: Int(part.height * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
  g.translateBy(x: 0, y: part.height * scale); g.scaleBy(x: scale, y: -scale); g.translateBy(x: -part.minX, y: -part.minY); draw(g); return g.makeImage()!
}
func save(_ im: CGImage, _ name: String, _ q: CGFloat) {
  try! NSBitmapImageRep(cgImage: im).representation(using: .jpeg, properties: [.compressionFactor: q])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1] + "/" + name))
}
let clear = picture(5); save(clear, "sharpen-clear.jpg", 0.75)
// 100 pixels wide with a soft edge of half a pixel, as a poor scan has.
let k = 100 / CGFloat(clear.width), whole = CIImage(cgImage: clear)
let soft = whole.clampedToExtent().applyingGaussianBlur(sigma: Double(0.5 / k)).cropped(to: whole.extent).applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": k])
save(CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(soft, from: CGRect(x: 0, y: 0, width: 100, height: 45))!, "sharpen-soft.jpg", 0.9)
