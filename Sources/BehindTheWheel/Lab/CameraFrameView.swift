import SwiftUI
import WheelCore

/// A camera frame with each face's box, its five landmark points and who it was recognised as.
struct CameraFrameView: View {
    let analysis: FrameAnalysis?
    var mirror = true
    var showPoints = true

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Rectangle().fill(Color.black)
                if let a = analysis, let frame = a.frame {
                    let fit = fitRect(CGSize(width: frame.width, height: frame.height), in: geo.size)
                    Image(decorative: frame, scale: 1)
                        .resizable()
                        .frame(width: fit.width, height: fit.height)
                        .scaleEffect(x: mirror ? -1 : 1, y: 1)
                        .position(x: fit.midX, y: fit.midY)
                    ForEach(a.faces) { face in
                        overlay(face, a, fit)
                    }
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "video.slash").font(.largeTitle)
                        Text("Waiting for the camera…")
                    }
                    .foregroundStyle(.secondary)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func fitRect(_ size: CGSize, in box: CGSize) -> CGRect {
        let s = min(box.width / size.width, box.height / size.height)
        let w = size.width * s, h = size.height * s
        return CGRect(x: (box.width - w) / 2, y: (box.height - h) / 2, width: w, height: h)
    }

    /// Normalised Vision coordinates (bottom-left origin) to view coordinates.
    private func toView(_ x: Double, _ y: Double, _ fit: CGRect) -> CGPoint {
        let nx = mirror ? 1 - x : x
        return CGPoint(x: fit.minX + nx * fit.width, y: fit.minY + (1 - y) * fit.height)
    }

    @ViewBuilder
    private func overlay(_ f: DetectedFace, _ a: FrameAnalysis, _ fit: CGRect) -> some View {
        let color: Color = f.isTrusted ? .green : (f.match?.match != nil ? .yellow : (f.embedding == nil ? .gray : .red))
        let p1 = toView(f.box.minX, f.box.maxY, fit), p2 = toView(f.box.maxX, f.box.minY, fit)
        let rect = CGRect(x: min(p1.x, p2.x), y: min(p1.y, p2.y), width: abs(p2.x - p1.x), height: abs(p2.y - p1.y))
        RoundedRectangle(cornerRadius: 6)
            .stroke(color, lineWidth: 3)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
        Text(f.label)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.85), in: Capsule())
            .foregroundStyle(.black)
            .position(x: rect.midX, y: max(12, rect.minY - 14))
        if showPoints, let five = f.five {
            ForEach(Array(five.array.enumerated()), id: \.offset) { _, p in
                let v = toView(p.x / a.imageSize.width, p.y / a.imageSize.height, fit)
                Circle().fill(Color.cyan).frame(width: 7, height: 7).position(v)
            }
        }
    }
}

/// The 512 numbers as a strip of coloured bars: blue is negative, orange positive.
struct EmbeddingStrip: View {
    let values: [Float]
    var body: some View {
        Canvas { ctx, size in
            guard !values.isEmpty else { return }
            let n = min(values.count, 128)
            let w = size.width / CGFloat(n)
            let maxAbs = max(values.prefix(n).map { abs($0) }.max() ?? 1, 1e-6)
            for i in 0..<n {
                let v = Double(values[i] / maxAbs)
                let color = v >= 0 ? Color.orange.opacity(0.25 + 0.75 * v) : Color.blue.opacity(0.25 + 0.75 * -v)
                ctx.fill(Path(CGRect(x: CGFloat(i) * w, y: 0, width: max(1, w - 0.5), height: size.height)), with: .color(color))
            }
        }
        .frame(height: 22)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

/// A score bar with the threshold marked on it.
struct ScoreBar: View {
    let name: String
    let score: Float
    let threshold: Float
    var detail: String?
    var trusted = true

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name).fontWeight(.medium)
                if !trusted { Text("(doesn't keep unlocked)").font(.caption2).foregroundStyle(.secondary) }
                Spacer()
                Text(String(format: "%.2f", score)).monospacedDigit()
                    .foregroundStyle(score >= threshold ? .green : .secondary)
            }
            .font(.callout)
            GeometryReader { g in
                let x = CGFloat(max(0, min(1, score))) * g.size.width
                let t = CGFloat(threshold) * g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.2))
                    Capsule().fill(score >= threshold ? Color.green : Color.orange).frame(width: max(4, x))
                    Rectangle().fill(Color.primary).frame(width: 2, height: 14).offset(x: t - 1)
                }
            }
            .frame(height: 8)
            if let detail { Text(detail).font(.caption2).foregroundStyle(.secondary) }
        }
    }
}
