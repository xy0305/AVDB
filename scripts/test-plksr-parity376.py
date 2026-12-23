#!/usr/bin/env python3
"""Build 376 (macOS CI): compile bundled VIPSL PLKSR-Rep CoverSR.mlpackage,
verify Core ML output parity vs PyTorch FP32 reference across compute units,
and measure per-tile & full-cover latency."""
import platform
import subprocess
import tempfile
from pathlib import Path

r = Path(__file__).resolve().parents[1]
out = r / "evidence-plksr376"
out.mkdir(exist_ok=True)
assert platform.system() == "Darwin", "macOS required"

SWIFT_MAIN = r'''
import Foundation
import CoreML
import CoreGraphics
import ImageIO
import Accelerate

func loadRGBA(_ url: URL) -> (w: Int, h: Int, bytes: [UInt8]) {
    let src = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let img = CGImageSourceCreateImageAtIndex(src, 0, nil)!
    let w = img.width, h = img.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.interpolationQuality = .none
    ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    return (w, h, buf)
}

func loadCG(_ url: URL) -> CGImage {
    let src = CGImageSourceCreateWithURL(url as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}

func diffStats(_ a: [UInt8], _ b: [UInt8], w: Int, h: Int) -> (maxD: Double, meanD: Double) {
    var maxD = 0.0, sumD = 0.0
    let n = w * h * 3
    for i in 0..<(w * h) {
        for c in 0..<3 {
            let d = abs(Double(a[i * 4 + c]) - Double(b[i * 4 + c]))
            if d > maxD { maxD = d }
            sumD += d
        }
    }
    return (maxD, sumD / Double(n))
}

let args = CommandLine.arguments
let modelURL = URL(fileURLWithPath: args[1])
let refInURL = URL(fileURLWithPath: args[2])
let refOutURL = URL(fileURLWithPath: args[3])
let fullCoverURL = URL(fileURLWithPath: args[4])
let outJSON = URL(fileURLWithPath: args[5])

let refIn = loadCG(refInURL)
let refOut = loadRGBA(refOutURL)
let fullCover = loadCG(fullCoverURL)

let sets: [(String, MLComputeUnits)] = [
    ("all", .all),
    ("cpuAndGPU", .cpuAndGPU),
    ("cpuAndNeuralEngine", .cpuAndNeuralEngine),
    ("cpuOnly", .cpuOnly),
]

var results: [[String: Any]] = []
for (name, units) in sets {
    let engine = try AICoverSREngine(modelURL: modelURL, computeUnits: units)
    let meta = (engine.model.modelDescription.metadata[.creatorDefinedKey] as? [String: String]) ?? [:]
    let tileOutCG = try engine.upscale(refIn)
    var outBuf = [UInt8](repeating: 0, count: 512 * 512 * 4)
    let ctx = CGContext(data: &outBuf, width: 512, height: 512, bitsPerComponent: 8, bytesPerRow: 512 * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.draw(tileOutCG, in: CGRect(x: 0, y: 0, width: 512, height: 512))
    let stats = diffStats(outBuf, refOut.bytes, w: 512, h: 512)

    for _ in 0..<3 { _ = try engine.upscale(refIn) }
    var tileMs: [Double] = []
    for _ in 0..<10 {
        let t0 = CFAbsoluteTimeGetCurrent()
        _ = try engine.upscale(refIn)
        tileMs.append((CFAbsoluteTimeGetCurrent() - t0) * 1000.0)
    }
    tileMs.sort()
    let tileMedian = tileMs[tileMs.count / 2]

    let tf0 = CFAbsoluteTimeGetCurrent()
    let fullOut = try engine.upscale(fullCover)
    let fullMs = (CFAbsoluteTimeGetCurrent() - tf0) * 1000.0

    let row: [String: Any] = [
        "computeUnits": name,
        "source": meta["source"] ?? "",
        "checkpoint": meta["checkpoint"] ?? "",
        "tileMaxRGBDiff255": stats.maxD,
        "tileMeanRGBDiff255": stats.meanD,
        "tileMedianMs": tileMedian,
        "tileSamplesMs": tileMs,
        "fullCoverIn": "\(fullCover.width)x\(fullCover.height)",
        "fullCoverOut": "\(fullOut.width)x\(fullOut.height)",
        "fullCoverMs": fullMs,
    ]
    results.append(row)
    let pad = name.padding(toLength: 20, withPad: " ", startingAt: 0)
    print(pad + String(format: "maxDiff=%.2f/255 meanDiff=%.3f/255 tileMedian=%.1fms full=%.1fms",
                       stats.maxD, stats.meanD, tileMedian, fullMs))
}

let payload: [String: Any] = [
    "modelVersion": AICoverSREngine.modelVersion,
    "results": results,
]
let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
try data.write(to: outJSON)
'''

with tempfile.TemporaryDirectory() as td:
    td = Path(td)
    subprocess.run(["xcrun", "coremlcompiler", "compile", str(r / "AVDB/Resources/CoverSR.mlpackage"), str(td)], check=True)
    main_swift = td / "main.swift"
    main_swift.write_text(SWIFT_MAIN)
    exe = td / "parity"
    subprocess.run([
        "xcrun", "swiftc", "-O", "-target", "arm64-apple-macos14.4", "-o", str(exe),
        str(r / "AVDB/Services/AICoverPolicy.swift"),
        str(r / "AVDB/Services/AICoverSREngine.swift"),
        str(main_swift),
    ], check=True)
    res_json = out / "parity.json"
    subprocess.run([
        str(exe),
        str(td / "CoverSR.mlmodelc"),
        str(r / "scripts/fixtures376/ref_in_128.png"),
        str(r / "scripts/fixtures376/ref_out_512_fp32.png"),
        str(r / "scripts/fixtures286/ipx706_front_378x538.jpg"),
        str(res_json),
    ], check=True)
    du = subprocess.check_output(["du", "-sh", str(td / "CoverSR.mlmodelc")], text=True).strip()
    print("compiled CoverSR.mlmodelc size:", du)
    (out / "compiled_size.txt").write_text(du + "\n")
