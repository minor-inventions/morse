import Foundation
import Vision
import AppKit
let path = CommandLine.arguments[1]
let img = NSImage(contentsOfFile: path)!
var rect = NSRect.zero
let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
func run(_ level: VNRequestTextRecognitionLevel) -> (Double, [VNRecognizedTextObservation]) {
  let req = VNRecognizeTextRequest(); req.recognitionLevel = level; req.usesLanguageCorrection = level == .accurate
  let t = Date(); try! VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
  return (Date().timeIntervalSince(t) * 1000, req.results ?? [])
}
for level in [VNRequestTextRecognitionLevel.fast, .accurate] {
  var times: [Double] = []; var obs: [VNRecognizedTextObservation] = []
  for _ in 0..<6 { let (ms, o) = run(level); times.append(ms); obs = o }
  let warm = times.dropFirst().sorted()
  print(level == .fast ? "fast" : "accurate", "first ms:", Int(times[0]), "median warm ms:", Int(warm[warm.count/2]), "lines:", obs.count)
  if level == .accurate { for o in obs.prefix(40) { let b = o.boundingBox; print(String(format: "  %@  x=%.0f y=%.0f w=%.0f h=%.0f (points, top-left)", o.topCandidates(1)[0].string, b.minX*1440, (1-b.maxY)*900, b.width*1440, b.height*900)) } }
}
