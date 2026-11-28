// EcoCaptureCLI — batch photogrammetry for the EcoBottle asset pipeline.
//
// For every sub-folder of <input-dir> that contains photos, runs a RealityKit
// PhotogrammetrySession and writes <output-dir>/<folder-name>.usdz.
//
// Usage:
//   EcoCaptureCLI <input-dir> <output-dir> [options]
//
// Exit codes: 0 = all folders OK (or skipped), 1 = at least one folder failed,
//             2 = usage error, 3 = photogrammetry unsupported on this machine.

import Foundation
#if canImport(RealityKit)
import RealityKit
#endif

// MARK: - Options

struct Options {
    var inputDir: URL
    var outputDir: URL
    var detail: String = "medium"          // preview | reduced | medium | full
    var ordering: String = "unordered"     // unordered | sequential
    var sensitivity: String = "normal"     // normal | high
    var objectMasking: Bool = true
    var overwrite: Bool = false
    var minImages: Int = 10
    var only: [String] = []                // restrict to these sub-folder names
    var dryRun: Bool = false
}

let validDetails = ["preview", "reduced", "medium", "full"]
let validOrderings = ["unordered", "sequential"]
let validSensitivities = ["normal", "high"]
let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "dng"]

let usageText = """
EcoCaptureCLI — batch Object Capture (RealityKit PhotogrammetrySession)

USAGE:
  EcoCaptureCLI <input-dir> <output-dir> [options]

  Every sub-folder of <input-dir> holding >= --min-images photos becomes
  <output-dir>/<folder-name>.usdz . Folders are processed sequentially.

OPTIONS:
  --detail <level>        preview | reduced | medium | full      (default: medium)
  --ordering <mode>       unordered | sequential                 (default: unordered)
                          use 'sequential' for turntable / video-frame bursts
  --sensitivity <mode>    normal | high                          (default: normal)
                          'high' helps low-texture objects (smooth stones, plastic)
  --no-masking            disable automatic object masking (use when the object
                          fills the frame or the background is part of the scan)
  --min-images <n>        skip folders with fewer images         (default: 10)
  --only <name>[,<name>]  only process the named sub-folders
  --overwrite             re-create .usdz files that already exist
  --dry-run               list what would be processed, do nothing
  -h, --help              show this help

NOTES:
  'raw' detail is intentionally not exposed (it is not a single .usdz).
  Requires macOS 13+ and a Mac with Apple silicon or a GPU with >= 4 GB VRAM.
"""

func printErr(_ s: String) {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
}

func fail(_ message: String, code: Int32 = 2) -> Never {
    printErr("error: \(message)")
    printErr("run with --help for usage")
    exit(code)
}

func parseArguments(_ args: [String]) -> Options {
    var positional: [String] = []
    var detail = "medium", ordering = "unordered", sensitivity = "normal"
    var masking = true, overwrite = false, dryRun = false
    var minImages = 10
    var only: [String] = []

    var i = 0
    func value(for flag: String) -> String {
        i += 1
        guard i < args.count else { fail("missing value for \(flag)") }
        return args[i]
    }
    while i < args.count {
        let a = args[i]
        switch a {
        case "-h", "--help":
            print(usageText)
            exit(0)
        case "--detail":
            detail = value(for: a).lowercased()
        case "--ordering":
            ordering = value(for: a).lowercased()
        case "--sensitivity":
            sensitivity = value(for: a).lowercased()
        case "--no-masking":
            masking = false
        case "--overwrite":
            overwrite = true
        case "--dry-run":
            dryRun = true
        case "--min-images":
            let v = value(for: a)
            guard let n = Int(v), n >= 1 else { fail("--min-images expects a positive integer, got '\(v)'") }
            minImages = n
        case "--only":
            only = value(for: a).split(separator: ",").map { String($0) }
        default:
            if a.hasPrefix("--") { fail("unknown option '\(a)'") }
            positional.append(a)
        }
        i += 1
    }

    guard positional.count == 2 else { fail("expected <input-dir> and <output-dir>, got \(positional.count) positional argument(s)") }
    guard validDetails.contains(detail) else { fail("--detail must be one of \(validDetails.joined(separator: "|")), got '\(detail)'") }
    guard validOrderings.contains(ordering) else { fail("--ordering must be one of \(validOrderings.joined(separator: "|")), got '\(ordering)'") }
    guard validSensitivities.contains(sensitivity) else { fail("--sensitivity must be one of \(validSensitivities.joined(separator: "|")), got '\(sensitivity)'") }

    let inURL = URL(fileURLWithPath: (positional[0] as NSString).expandingTildeInPath).standardizedFileURL
    let outURL = URL(fileURLWithPath: (positional[1] as NSString).expandingTildeInPath).standardizedFileURL
    return Options(inputDir: inURL, outputDir: outURL, detail: detail, ordering: ordering,
                   sensitivity: sensitivity, objectMasking: masking, overwrite: overwrite,
                   minImages: minImages, only: only, dryRun: dryRun)
}

// MARK: - Folder discovery

struct CaptureJob {
    let name: String
    let folder: URL
    let imageCount: Int
    let output: URL
}

func countImages(in folder: URL) -> Int {
    let fm = FileManager.default
    guard let items = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                  options: [.skipsHiddenFiles]) else { return 0 }
    return items.filter { imageExtensions.contains($0.pathExtension.lowercased()) }.count
}

func discoverJobs(_ opts: Options) -> (jobs: [CaptureJob], skipped: [(String, String)]) {
    let fm = FileManager.default
    var isDir: ObjCBool = false
    guard fm.fileExists(atPath: opts.inputDir.path, isDirectory: &isDir), isDir.boolValue else {
        fail("input directory does not exist: \(opts.inputDir.path)")
    }
    let entries: [URL]
    do {
        entries = try fm.contentsOfDirectory(at: opts.inputDir, includingPropertiesForKeys: [.isDirectoryKey],
                                             options: [.skipsHiddenFiles])
    } catch {
        fail("cannot read input directory: \(error.localizedDescription)")
    }
    var jobs: [CaptureJob] = []
    var skipped: [(String, String)] = []
    for url in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
        guard values?.isDirectory == true else { continue }
        let name = url.lastPathComponent
        if !opts.only.isEmpty && !opts.only.contains(name) { continue }
        let n = countImages(in: url)
        if n < opts.minImages {
            skipped.append((name, "only \(n) image(s), need >= \(opts.minImages)"))
            continue
        }
        let out = opts.outputDir.appendingPathComponent(name + ".usdz")
        if fm.fileExists(atPath: out.path) && !opts.overwrite {
            skipped.append((name, "\(out.lastPathComponent) already exists (use --overwrite)"))
            continue
        }
        jobs.append(CaptureJob(name: name, folder: url, imageCount: n, output: out))
    }
    return (jobs, skipped)
}

// MARK: - Progress printing

let stdoutIsTTY = isatty(STDOUT_FILENO) != 0

final class ProgressPrinter {
    private var lastBucket = -1
    func update(name: String, fraction: Double) {
        let pct = Int((fraction * 100).rounded())
        if stdoutIsTTY {
            print("\r  [\(name)] \(pct)%   ", terminator: "")
            fflush(stdout)
        } else {
            let bucket = pct / 10
            if bucket != lastBucket {
                lastBucket = bucket
                print("  [\(name)] \(pct)%")
            }
        }
    }
    func finishLine() {
        if stdoutIsTTY { print("") }
    }
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let s = Int(seconds.rounded())
    return String(format: "%02d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
}

// MARK: - Reconstruction

enum CaptureError: Error, CustomStringConvertible {
    case unsupported
    case sessionFailed(String)
    case noOutput

    var description: String {
        switch self {
        case .unsupported: return "PhotogrammetrySession is not supported on this machine"
        case .sessionFailed(let m): return m
        case .noOutput: return "session finished without producing a model file"
        }
    }
}

#if canImport(RealityKit)

/// Set from the SIGINT handler so the running session can be cancelled cleanly.
var cancelRequested = false
var cancelCurrentSession: (() -> Void)?

@available(macOS 13.0, *)
func makeConfiguration(_ opts: Options) -> PhotogrammetrySession.Configuration {
    var config = PhotogrammetrySession.Configuration()
    config.sampleOrdering = (opts.ordering == "sequential") ? .sequential : .unordered
    config.featureSensitivity = (opts.sensitivity == "high") ? .high : .normal
    config.isObjectMaskingEnabled = opts.objectMasking
    return config
}

@available(macOS 13.0, *)
func detailLevel(_ name: String) -> PhotogrammetrySession.Request.Detail {
    switch name {
    case "preview": return .preview
    case "reduced": return .reduced
    case "full": return .full
    default: return .medium
    }
}

@available(macOS 13.0, *)
func reconstruct(job: CaptureJob, opts: Options) async throws {
    let session: PhotogrammetrySession
    do {
        session = try PhotogrammetrySession(input: job.folder, configuration: makeConfiguration(opts))
    } catch {
        throw CaptureError.sessionFailed("cannot create session: \(error.localizedDescription)")
    }
    cancelCurrentSession = { session.cancel() }
    defer { cancelCurrentSession = nil }

    let request = PhotogrammetrySession.Request.modelFile(url: job.output, detail: detailLevel(opts.detail))
    do {
        try session.process(requests: [request])
    } catch {
        throw CaptureError.sessionFailed("cannot start request: \(error.localizedDescription)")
    }

    let printer = ProgressPrinter()
    var requestError: Error?
    var produced = false
    var invalidSamples = 0

    for try await output in session.outputs {
        switch output {
        case .inputComplete:
            print("  [\(job.name)] input loaded, reconstructing…")
        case .requestProgress(_, let fraction):
            printer.update(name: job.name, fraction: fraction)
        case .requestProgressInfo(_, let info):
            if let eta = info.estimatedRemainingTime, !stdoutIsTTY {
                _ = eta // ETA is only shown in verbose TTY mode; keep logs compact
            }
        case .requestComplete(_, let result):
            printer.finishLine()
            if case .modelFile(let url) = result {
                produced = true
                print("  [\(job.name)] wrote \(url.path)")
            }
        case .requestError(_, let error):
            printer.finishLine()
            requestError = error
        case .processingComplete:
            printer.finishLine()
        case .invalidSample(let id, let reason):
            invalidSamples += 1
            printErr("  [\(job.name)] invalid sample #\(id): \(reason)")
        case .skippedSample(let id):
            printErr("  [\(job.name)] skipped sample #\(id)")
        case .automaticDownsampling:
            print("  [\(job.name)] note: input automatically downsampled (not enough memory for full resolution)")
        case .processingCancelled:
            printer.finishLine()
            throw CaptureError.sessionFailed("cancelled")
        @unknown default:
            break
        }
    }

    if let e = requestError {
        throw CaptureError.sessionFailed(e.localizedDescription)
    }
    if cancelRequested {
        throw CaptureError.sessionFailed("cancelled")
    }
    if !produced || !FileManager.default.fileExists(atPath: job.output.path) {
        throw CaptureError.noOutput
    }
    if invalidSamples > 0 {
        print("  [\(job.name)] warning: \(invalidSamples) invalid sample(s) were ignored")
    }
}

@available(macOS 13.0, *)
func runAll(_ opts: Options) async -> Int32 {
    guard PhotogrammetrySession.isSupported else {
        printErr("error: \(CaptureError.unsupported)")
        printErr("       Object Capture needs macOS 13+ and Apple silicon (or a GPU with 4 GB VRAM and ray tracing).")
        return 3
    }

    let (jobs, skipped) = discoverJobs(opts)
    for (name, why) in skipped { print("skip  \(name): \(why)") }
    if jobs.isEmpty {
        print("nothing to do (no eligible sub-folders in \(opts.inputDir.path))")
        return 0
    }
    print("will reconstruct \(jobs.count) folder(s): detail=\(opts.detail) ordering=\(opts.ordering) " +
          "sensitivity=\(opts.sensitivity) masking=\(opts.objectMasking)")
    for j in jobs { print("  - \(j.name): \(j.imageCount) images -> \(j.output.path)") }
    if opts.dryRun { return 0 }

    do {
        try FileManager.default.createDirectory(at: opts.outputDir, withIntermediateDirectories: true)
    } catch {
        printErr("error: cannot create output directory: \(error.localizedDescription)")
        return 1
    }

    // Graceful Ctrl-C: cancel the running session instead of killing mid-write.
    signal(SIGINT, SIG_IGN)
    let sigSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    sigSource.setEventHandler {
        cancelRequested = true
        printErr("\ninterrupt received — cancelling current reconstruction…")
        cancelCurrentSession?()
    }
    sigSource.resume()

    var succeeded: [String] = []
    var failed: [(String, String)] = []
    let started = Date()

    for (index, job) in jobs.enumerated() {
        if cancelRequested { failed.append((job.name, "not started (cancelled)")); continue }
        print("[\(index + 1)/\(jobs.count)] \(job.name)")
        let t0 = Date()
        do {
            try await reconstruct(job: job, opts: opts)
            succeeded.append(job.name)
            print("  [\(job.name)] done in \(formatDuration(Date().timeIntervalSince(t0)))")
        } catch {
            let message = (error as? CaptureError)?.description ?? error.localizedDescription
            printErr("  [\(job.name)] FAILED: \(message)")
            try? FileManager.default.removeItem(at: job.output)   // never leave a half-written file
            failed.append((job.name, message))
        }
    }

    print("")
    print("summary: \(succeeded.count) succeeded, \(failed.count) failed, \(skipped.count) skipped, " +
          "total \(formatDuration(Date().timeIntervalSince(started)))")
    for (name, why) in failed { print("  failed: \(name) — \(why)") }
    return failed.isEmpty ? 0 : 1
}

let options = parseArguments(Array(CommandLine.arguments.dropFirst()))
if #available(macOS 13.0, *) {
    let code = await runAll(options)
    exit(code)
} else {
    printErr("error: macOS 13 or newer is required")
    exit(3)
}

#else

// RealityKit is not available in this SDK/platform: keep the tool compiling and explain.
let options = parseArguments(Array(CommandLine.arguments.dropFirst()))
_ = options
printErr("error: this build of EcoCaptureCLI was compiled without RealityKit (canImport(RealityKit) == false).")
printErr("       Build on macOS 13+ with Xcode to enable PhotogrammetrySession.")
exit(3)

#endif
