import AppKit
import CoreGraphics
import Foundation
import SwiftUI

nonisolated struct DominantRGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }
}

nonisolated enum ArtworkColorExtractor {
    /// Extracts a vibrant dominant color from a CGImage by sampling a tiny 16x16 RGBA buffer (< 0.2ms).
    static func extractDominantRGB(from image: CGImage) -> DominantRGB? {
        let size = 16
        let bytesPerPixel = 4
        let bytesPerRow = size * bytesPerPixel
        var pixels = [UInt8](repeating: 0, count: size * size * bytesPerPixel)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &pixels,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }

        ctx.interpolationQuality = .low
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))

        // Accumulate weighted vibrant pixels
        var weightedR = 0.0
        var weightedG = 0.0
        var weightedB = 0.0
        var totalWeight = 0.0

        var fallbackR = 0.0
        var fallbackG = 0.0
        var fallbackB = 0.0
        var fallbackCount = 0.0

        for idx in stride(from: 0, to: pixels.count, by: bytesPerPixel) {
            let a = Double(pixels[idx + 3]) / 255.0
            guard a > 0.25 else { continue }
            let r = Double(pixels[idx]) / 255.0
            let g = Double(pixels[idx + 1]) / 255.0
            let b = Double(pixels[idx + 2]) / 255.0

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let saturation = maxC > 0.001 ? (delta / maxC) : 0.0
            let brightness = maxC

            fallbackR += r
            fallbackG += g
            fallbackB += b
            fallbackCount += 1.0

            // Favor saturated, mid-to-bright colors so the Liquid Glass border tint looks luminous
            guard brightness > 0.18 && brightness < 0.96 && saturation > 0.18 else { continue }
            let weight = (saturation * saturation) * (0.5 + brightness * 0.5)
            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }

        if totalWeight > 0.001 {
            return boostVisibility(
                r: weightedR / totalWeight,
                g: weightedG / totalWeight,
                b: weightedB / totalWeight
            )
        }
        guard fallbackCount > 0 else { return nil }
        return boostVisibility(
            r: fallbackR / fallbackCount,
            g: fallbackG / fallbackCount,
            b: fallbackB / fallbackCount
        )
    }

    static func extractDominantRGB(from nsImage: NSImage) -> DominantRGB? {
        var rect = CGRect(origin: .zero, size: nsImage.size)
        guard let cg = nsImage.cgImage(forProposedRect: &rect, context: nil, hints: nil) else {
            return nil
        }
        return extractDominantRGB(from: cg)
    }

    private static func boostVisibility(r: Double, g: Double, b: Double) -> DominantRGB {
        let maxC = max(r, max(g, b))
        // Lift very dark colors slightly so they remain legible on a dark obsidian notch border
        let scale: Double = (maxC > 0.01 && maxC < 0.55) ? (0.55 / maxC) : 1.0
        return DominantRGB(
            red: min(1.0, max(0.0, r * scale)),
            green: min(1.0, max(0.0, g * scale)),
            blue: min(1.0, max(0.0, b * scale))
        )
    }
}

nonisolated struct LyricCue: Equatable, Sendable {
    let timestamp: TimeInterval
    let text: String
}

nonisolated struct ParsedLyrics: Equatable, Sendable {
    let syncedCues: [LyricCue]
    let plainLines: [String]

    var isEmpty: Bool {
        syncedCues.isEmpty && plainLines.isEmpty
    }

    func line(at elapsed: TimeInterval, duration: TimeInterval) -> String? {
        if !syncedCues.isEmpty {
            // Find the last cue whose timestamp <= elapsed
            var active: String? = syncedCues.first?.text
            for cue in syncedCues {
                if cue.timestamp <= elapsed + 0.35 {
                    active = cue.text
                } else {
                    break
                }
            }
            return active
        }
        guard !plainLines.isEmpty else { return nil }
        guard duration > 1 else { return plainLines.first }
        let ratio = min(max(elapsed / duration, 0.0), 0.999)
        let idx = min(plainLines.count - 1, max(0, Int(ratio * Double(plainLines.count))))
        return plainLines[idx]
    }
}

nonisolated enum MusicLyricsParser {
    /// Parses synced LRC text (`[mm:ss.xx] line`) or falls back to cleaned plain lines.
    static func parse(_ raw: String) -> ParsedLyrics {
        let lines = raw.components(separatedBy: .newlines)
        var cues: [LyricCue] = []
        var plain: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }

            let extracted = extractLRCCues(from: trimmed)
            if !extracted.isEmpty {
                cues.append(contentsOf: extracted)
            } else if !trimmed.hasPrefix("[") || !trimmed.hasSuffix("]") {
                plain.append(trimmed)
            }
        }

        cues.sort { $0.timestamp < $1.timestamp }
        return ParsedLyrics(syncedCues: cues, plainLines: plain)
    }

    private static func extractLRCCues(from line: String) -> [LyricCue] {
        var remaining = Substring(line)
        var timestamps: [TimeInterval] = []

        while remaining.first == "[" {
            guard let closeIdx = remaining.firstIndex(of: "]") else { break }
            let tag = String(remaining[remaining.index(after: remaining.startIndex)..<closeIdx])
            if let seconds = parseLRCTimestamp(tag) {
                timestamps.append(seconds)
                remaining = remaining[remaining.index(after: closeIdx)...]
            } else {
                break
            }
        }

        guard !timestamps.isEmpty else { return [] }
        let lyricText = remaining.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lyricText.isEmpty else { return [] }
        return timestamps.map { LyricCue(timestamp: $0, text: lyricText) }
    }

    private static func parseLRCTimestamp(_ tag: String) -> TimeInterval? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2,
              let mins = Double(parts[0]),
              let secs = Double(parts[1]) else {
            return nil
        }
        return mins * 60.0 + secs
    }

    /// 100% offline local `.lrc` lookup in common user lyrics directories.
    static func loadLocalLRC(title: String, artist: String) -> String? {
        let cleanTitle = sanitizeFilename(title)
        let cleanArtist = sanitizeFilename(artist)
        guard !cleanTitle.isEmpty else { return nil }

        let home = FileManager.default.homeDirectoryForCurrentUser
        let searchDirs: [URL] = [
            home.appendingPathComponent("Music/Lyrics"),
            home.appendingPathComponent(".lyrics"),
            home.appendingPathComponent("Library/Application Support/MonoHub/Lyrics")
        ]

        var candidateNames: [String] = []
        if !cleanArtist.isEmpty {
            candidateNames.append("\(cleanArtist) - \(cleanTitle).lrc")
            candidateNames.append("\(cleanTitle) - \(cleanArtist).lrc")
        }
        candidateNames.append("\(cleanTitle).lrc")

        let fm = FileManager.default
        for dir in searchDirs {
            for name in candidateNames {
                let url = dir.appendingPathComponent(name)
                if fm.fileExists(atPath: url.path),
                   let content = try? String(contentsOf: url, encoding: .utf8),
                   !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return content
                }
            }
        }
        return nil
    }

    private static func sanitizeFilename(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return raw.components(separatedBy: forbidden).joined(separator: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
