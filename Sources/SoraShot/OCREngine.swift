import AppKit
import CoreGraphics
import CoreML
import ImageIO
import os
import UniformTypeIdentifiers
import Vision

struct OCRResult: Sendable, Codable {
    let plainText: String
    let markdownTable: String?
    let tsvTable: String?
    var hasTable: Bool { markdownTable != nil }
}

enum OCREngine {
    private struct TextBlock {
        let text: String
        let minX: CGFloat
        let maxX: CGFloat
        let midY: CGFloat
        let height: CGFloat
    }

    static func recognize(cgImage: CGImage) async -> OCRResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                if let helperResult = runInHelperProcess(cgImage: cgImage) {
                    continuation.resume(returning: helperResult)
                } else {
                    continuation.resume(returning: performOCR(on: cgImage))
                }
            }
        }
    }

    /// Runs Vision OCR in an ephemeral child process (`SoraShot --ocr-helper <path>`)
    /// so Vision/CoreML models are released by the OS immediately after recognition.
    private static func runInHelperProcess(cgImage: CGImage) -> OCRResult? {
        let exeURL = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        guard FileManager.default.isExecutableFile(atPath: exeURL.path) else { return nil }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sorashot-ocr-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        guard let dest = CGImageDestinationCreateWithURL(tempURL as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }

        let proc = Process()
        proc.executableURL = exeURL
        proc.arguments = ["--ocr-helper", tempURL.path]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        do {
            try proc.run()
            let outputBox = OSAllocatedUnfairLock(initialState: Data())
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                outputBox.withLock { $0 = data }
                group.leave()
            }
            if group.wait(timeout: .now() + 45) == .timedOut {
                if proc.isRunning {
                    proc.terminate()
                    let pid = proc.processIdentifier
                    DispatchQueue.global().asyncAfter(deadline: .now() + 1.0) {
                        if proc.isRunning { Darwin.kill(pid, SIGKILL) }
                    }
                    proc.waitUntilExit()
                }
                return OCRResult(plainText: "", markdownTable: nil, tsvTable: nil)
            }
            proc.waitUntilExit()
            let data = outputBox.withLock { $0 }
            guard proc.terminationStatus == 0, !data.isEmpty else { return nil }
            return try JSONDecoder().decode(OCRResult.self, from: data)
        } catch {
            if proc.isRunning { proc.terminate() }
            return nil
        }
    }

    static func runHelper(imagePath: String) -> Int32 {
        let url = URL(fileURLWithPath: imagePath)
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            return 1
        }
        let result = performOCR(on: cgImage)
        guard let data = try? JSONEncoder().encode(result) else { return 2 }
        FileHandle.standardOutput.write(data)
        return 0
    }

    private static func performOCR(on cgImage: CGImage) -> OCRResult {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate

        let preferredTag: String
        switch AppLanguage.current {
        case .en: preferredTag = "en-US"
        case .pt: preferredTag = "pt-BR"
        case .zh: preferredTag = "zh-Hans"
        case .es: preferredTag = "es-ES"
        }
        let langs = preferredTag == "en-US" ? ["en-US"] : [preferredTag, "en-US"]

        // Revision 2 avoids ~30s+ Neural Engine model compilation stalls on macOS while keeping high accuracy.
        let newest = request.revision
        if VNRecognizeTextRequest.supportedRevisions.contains(VNRecognizeTextRequestRevision2) {
            request.revision = VNRecognizeTextRequestRevision2
            let known = Set((try? request.supportedRecognitionLanguages()) ?? [])
            if !langs.allSatisfy(known.contains) {
                request.revision = newest
            }
        }

        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = false
        request.recognitionLanguages = langs

        if let cpu = MLComputeDevice.allComputeDevices.first(where: {
            if case .cpu = $0 { return true }
            return false
        }) {
            for stage in [VNComputeStage.main, .postProcessing] {
                request.setComputeDevice(cpu, for: stage)
            }
        }

        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
            let observations = request.results ?? []
            return buildResult(from: observations)
        } catch {
            return OCRResult(plainText: "", markdownTable: nil, tsvTable: nil)
        }
    }

    private static func buildResult(from observations: [VNRecognizedTextObservation]) -> OCRResult {
        let blocks: [TextBlock] = observations.compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            let box = obs.boundingBox
            return TextBlock(
                text: top.string.trimmingCharacters(in: .whitespacesAndNewlines),
                minX: box.minX,
                maxX: box.maxX,
                midY: box.midY,
                height: box.height
            )
        }.filter { !$0.text.isEmpty }

        guard !blocks.isEmpty else {
            return OCRResult(plainText: "", markdownTable: nil, tsvTable: nil)
        }

        // Sort top-to-bottom (higher midY is higher on screen in Vision normalized coords)
        let sorted = blocks.sorted { $0.midY > $1.midY }
        let heights = sorted.map(\.height).sorted()
        let medianHeight = heights[heights.count / 2]
        let rowTolerance = max(0.012, medianHeight * 0.55)

        // Group into rows
        var rows: [[TextBlock]] = []
        for block in sorted {
            if let lastIdx = rows.indices.last {
                let avgY = rows[lastIdx].map(\.midY).reduce(0, +) / CGFloat(rows[lastIdx].count)
                if abs(block.midY - avgY) <= rowTolerance {
                    rows[lastIdx].append(block)
                } else {
                    rows.append([block])
                }
            } else {
                rows.append([block])
            }
        }

        // Sort each row left-to-right
        for i in rows.indices {
            rows[i].sort { $0.minX < $1.minX }
        }

        let plainText = rows
            .map { $0.map(\.text).joined(separator: "  ") }
            .joined(separator: "\n")

        // Detect table structure: at least 2 rows with >= 2 separated cells
        let multiCellRows = rows.filter { $0.count >= 2 }
        if multiCellRows.count >= 2 {
            if let (md, tsv) = extractTable(from: rows) {
                return OCRResult(plainText: plainText, markdownTable: md, tsvTable: tsv)
            }
        }

        return OCRResult(plainText: plainText, markdownTable: nil, tsvTable: nil)
    }

    private static func extractTable(from rows: [[TextBlock]]) -> (String, String)? {
        // Cluster column start X positions
        let allStarts = rows.flatMap { $0.map(\.minX) }.sorted()
        guard !allStarts.isEmpty else { return nil }

        let colMergeThreshold: CGFloat = 0.045
        var columnAnchors: [CGFloat] = []
        for x in allStarts {
            if let last = columnAnchors.last, abs(x - last) <= colMergeThreshold {
                // Keep running average
                columnAnchors[columnAnchors.count - 1] = (last + x) / 2.0
            } else {
                columnAnchors.append(x)
            }
        }

        guard columnAnchors.count >= 2 else { return nil }

        var grid: [[String]] = []
        for row in rows {
            var cells = Array(repeating: "", count: columnAnchors.count)
            for block in row {
                // Find nearest column anchor
                var bestCol = 0
                var bestDist = CGFloat.greatestFiniteMagnitude
                for (colIdx, anchor) in columnAnchors.enumerated() {
                    let d = abs(block.minX - anchor)
                    if d < bestDist {
                        bestDist = d
                        bestCol = colIdx
                    }
                }
                if cells[bestCol].isEmpty {
                    cells[bestCol] = block.text
                } else {
                    cells[bestCol] += " " + block.text
                }
            }
            grid.append(cells)
        }

        // Ensure at least 2 columns actually have data across multiple rows
        let activeCols = (0..<columnAnchors.count).filter { col in
            grid.filter { !$0[col].isEmpty }.count >= 2
        }
        guard activeCols.count >= 2 else { return nil }

        let trimmedGrid = grid.map { row in activeCols.map { row[$0] } }
        let tsv = trimmedGrid.map { $0.joined(separator: "\t") }.joined(separator: "\n")

        guard let header = trimmedGrid.first else { return nil }
        let mdHeader = "| " + header.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
        let mdSep = "| " + header.map { _ in "---" }.joined(separator: " | ") + " |"
        let mdBody = trimmedGrid.dropFirst().map { row in
            "| " + row.map { $0.replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
        }
        let markdown = ([mdHeader, mdSep] + mdBody).joined(separator: "\n")

        return (markdown, tsv)
    }
}
