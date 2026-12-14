// Outlines Foreloop's lockup (D-059): the face mark beside lowercase "foreloop" in Satoshi Bold, at the metrics of
// logo round two's presentation (taste-board/themes/studies/logo-r2/logo-r2.css): the word tracked -0.045 em, the
// mark 0.62 em tall and centred on the word's box (line height 1 em plus 0.06 em below), 0.34 em between them.
// The word is drawn as outlines, so the app and the README need no font.
//
//   swift scripts/make-wordmark.swift <Satoshi-Bold.otf> <mark-face.svg> <fill hex> <out.svg>
import CoreText
import Foundation

let args = CommandLine.arguments
guard args.count == 5 else {
    FileHandle.standardError.write(Data("usage: make-wordmark.swift <Satoshi-Bold.otf> <mark-face.svg> <fill> <out.svg>\n".utf8))
    exit(2)
}
let (fontURL, markURL, fill, outURL) = (URL(fileURLWithPath: args[1]), URL(fileURLWithPath: args[2]), args[3],
                                        URL(fileURLWithPath: args[4]))

let em: CGFloat = 1000
guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor],
      let descriptor = descriptors.first else { fatalError("no font in \(fontURL.path)") }
let font = CTFontCreateWithFontDescriptor(descriptor, em, nil)

// The word, tracked as CSS letter-spacing tracks it: the same space after every letter.
let attributed = NSAttributedString(string: "foreloop", attributes: [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTKernAttributeName as String): -0.045 * em,
])
let line = CTLineCreateWithAttributedString(attributed)
let word = CGMutablePath()
for run in CTLineGetGlyphRuns(line) as! [CTRun] {
    let count = CTRunGetGlyphCount(run)
    var glyphs = [CGGlyph](repeating: 0, count: count)
    var positions = [CGPoint](repeating: .zero, count: count)
    CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
    CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
    for (glyph, position) in zip(glyphs, positions) {
        guard let path = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
        word.addPath(path, transform: CGAffineTransform(translationX: position.x, y: position.y))
    }
}

// CSS puts the baseline (line height - (ascent + descent)) / 2 + ascent below the line box's top.
let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
let baseline = (em - (ascent + descent)) / 2 + ascent
let boxCentre = (em + 0.06 * em) / 2
let markHeight = 0.62 * em, markScale = markHeight / 200, markWidth = 480 * markScale
let wordX = markWidth + 0.34 * em
let markTop = boxCentre - markHeight / 2

// Glyph outlines in SVG's downward y, from the word's baseline.
var d = ""
func number(_ value: CGFloat) -> String { String(format: "%.1f", value) }
func point(_ p: CGPoint) -> String { number(wordX + p.x) + "," + number(baseline - p.y) }
word.applyWithBlock { element in
    let e = element.pointee
    switch e.type {
    case .moveToPoint: d += "M" + point(e.points[0])
    case .addLineToPoint: d += "L" + point(e.points[0])
    case .addQuadCurveToPoint: d += "Q" + point(e.points[0]) + " " + point(e.points[1])
    case .addCurveToPoint: d += "C" + point(e.points[0]) + " " + point(e.points[1]) + " " + point(e.points[2])
    case .closeSubpath: d += "Z"
    @unknown default: break
    }
}

let markSVG = try String(contentsOf: markURL, encoding: .utf8)
guard let start = markSVG.range(of: " d=\""), let end = markSVG.range(of: "\"", range: start.upperBound..<markSVG.endIndex)
else { fatalError("no path in \(markURL.path)") }
let markPath = markSVG[start.upperBound..<end.lowerBound]

// The box runs from the mark's left edge to the word's last ink, and from the higher top to the lower bottom.
let bounds = word.boundingBoxOfPath
let top = min(markTop, baseline - bounds.maxY), bottom = max(markTop + markHeight, baseline - bounds.minY)
let right = wordX + bounds.maxX
let svg = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 \(number(top)) \(number(right)) \(number(bottom - top))" \
width="\(number(right / 10))" height="\(number((bottom - top) / 10))" role="img" aria-label="foreloop">
<path fill="\(fill)" fill-rule="evenodd" transform="translate(0,\(number(markTop))) scale(\(markScale))" d="\(markPath)"/>
<path fill="\(fill)" d="\(d)"/>
</svg>

"""
try svg.write(to: outURL, atomically: true, encoding: .utf8)
print("wrote \(outURL.path): \(number(right)) by \(number(bottom - top)) at 1000 units per em")
