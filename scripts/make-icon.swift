import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Draws the SociaSava app icon: a speech bubble with a download arrow.
// Usage: swift scripts/make-icon.swift <light|dark|tinted> <out.png>
let variant = CommandLine.arguments[1]
let size = 1024.0
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: size); ctx.scaleBy(x: 1, y: -1)  // top-left origin

func rgb(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
let terracotta = rgb(0.706, 0.314, 0.173), terracottaLight = rgb(0.898, 0.529, 0.373)
let cream = rgb(0.965, 0.949, 0.925), ink = rgb(0.075, 0.067, 0.063)

let (background, bubble, arrow): (CGColor, CGColor, CGColor) = switch variant {
case "dark": (ink, terracottaLight, ink)
case "tinted": (rgb(0, 0, 0), rgb(1, 1, 1), rgb(0, 0, 0))   // iOS tints the white parts
default: (terracotta, cream, terracotta)
}

ctx.setFillColor(background); ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

// Speech bubble: a rounded square with a soft tail at the bottom left.
let body = CGRect(x: 232, y: 222, width: 560, height: 500)
let radius = 150.0
let path = CGMutablePath()
path.addRoundedRect(in: body, cornerWidth: radius, cornerHeight: radius)
let tail = CGMutablePath()
tail.move(to: CGPoint(x: body.minX + 112, y: body.maxY - 60))
tail.addQuadCurve(to: CGPoint(x: body.minX + 86, y: body.maxY + 92), control: CGPoint(x: body.minX + 116, y: body.maxY + 40))
tail.addQuadCurve(to: CGPoint(x: body.minX + 262, y: body.maxY - 30), control: CGPoint(x: body.minX + 176, y: body.maxY + 62))
tail.closeSubpath()
ctx.setFillColor(bubble); ctx.addPath(path); ctx.fillPath(); ctx.addPath(tail); ctx.fillPath()
ctx.setStrokeColor(bubble); ctx.setLineWidth(34); ctx.setLineJoin(.round); ctx.addPath(tail); ctx.strokePath()

// Download arrow centred in the bubble, plus a tray line.
ctx.setStrokeColor(arrow); ctx.setLineWidth(62); ctx.setLineCap(.round); ctx.setLineJoin(.round)
let cx = body.midX, top = body.minY + 104, tip = body.maxY - 196
ctx.move(to: CGPoint(x: cx, y: top)); ctx.addLine(to: CGPoint(x: cx, y: tip)); ctx.strokePath()
ctx.move(to: CGPoint(x: cx - 112, y: tip - 112)); ctx.addLine(to: CGPoint(x: cx, y: tip)); ctx.addLine(to: CGPoint(x: cx + 112, y: tip - 112)); ctx.strokePath()
ctx.move(to: CGPoint(x: cx - 150, y: body.maxY - 92)); ctx.addLine(to: CGPoint(x: cx + 150, y: body.maxY - 92)); ctx.strokePath()

let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[2]) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); _ = CGImageDestinationFinalize(dest)
