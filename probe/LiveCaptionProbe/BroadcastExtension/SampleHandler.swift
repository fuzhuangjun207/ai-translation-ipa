import ReplayKit

/// Broadcast Upload Extension entry point (iOS < 27 fallback path;
/// deprecated in iOS 27 in favour of ScreenCaptureKit, still the
/// compatibility route for older systems).
///
/// PROBE ONLY: measures `.audioApp` (system/app playback audio).
/// `.audioMic` is counted and discarded so a test can prove the
/// microphone is NOT the source. Video frames are dropped.
/// No translation, no ASR, no audio upload in this prototype.
/// The extension process has a tight (~50 MB, undocumented) memory
/// budget: keep allocations minimal and never load a speech model here.
final class SampleHandler: RPBroadcastSampleHandler {
    private var metrics = ProbeMetrics()
    private var lastWrite = Date.distantPast

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        metrics = ProbeMetrics()
        metrics.source = "replaykit-audioApp"
        metrics.note = "broadcastStarted"
        pcmFileBytes = 0
        flush(force: true)
    }

    override func broadcastPaused() {
        metrics.note = "broadcastPaused"
        flush(force: true)
    }

    override func broadcastResumed() {
        metrics.note = "broadcastResumed"
        flush(force: true)
    }

    override func broadcastFinished() {
        metrics.note = "broadcastFinished"
        flush(force: true)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        switch sampleBufferType {
        case .audioApp:
            guard let level = AudioLevel.measure(sampleBuffer) else { return }
            metrics.appAudioBuffers += 1
            metrics.appAudioBytes += level.bytes
            metrics.sampleRate = level.sampleRate
            metrics.channels = level.channels
            metrics.lastRMSdBFS = level.rmsDBFS
            metrics.peakRMSdBFS = max(metrics.peakRMSdBFS, level.rmsDBFS)
            metrics.lastBufferAt = Date()
            // Forward raw PCM to the host app via an App Group ring
            // file (capped, wraps). ASR runs in the host / server,
            // never inside this memory-limited extension.
            metrics.pcmBytesWritten += appendPCM(sampleBuffer)
            flush(force: false)
        case .audioMic:
            // Discarded on purpose. A rising counter means the picker
            // microphone was enabled and the test is invalid as proof
            // of system-audio capture.
            metrics.micBuffersDiscarded += 1
            flush(force: false)
        case .video:
            metrics.videoFramesDropped += 1
        @unknown default:
            break
        }
    }

    private var pcmHandle: FileHandle?
    private var pcmFileBytes = 0
    private func appendPCM(_ sampleBuffer: CMSampleBuffer) -> Int {
        guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return 0 }
        var length = 0
        var ptr: UnsafeMutablePointer<Int8>?
        guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                          totalLengthOut: &length,
                                          dataPointerOut: &ptr) == kCMBlockBufferNoErr,
              let base = ptr, length > 0 else { return 0 }
        if pcmHandle == nil {
            guard let dir = ProbeStore.sharedContainerURL else { return 0 }
            let url = dir.appendingPathComponent("pcm_ring.raw")
            if !FileManager.default.fileExists(atPath: url.path) {
                FileManager.default.createFile(atPath: url.path, contents: nil)
            }
            pcmHandle = try? FileHandle(forWritingTo: url)
        }
        guard let handle = pcmHandle else { return 0 }
        if pcmFileBytes > 8 * 1024 * 1024 { // wrap ring at 8 MB
            try? handle.seek(toOffset: 0)
            pcmFileBytes = 0
        }
        let data = Data(bytes: base, count: length)
        try? handle.write(contentsOf: data)
        pcmFileBytes += length
        return length
    }

    private func flush(force: Bool) {
        let now = Date()
        guard force || now.timeIntervalSince(lastWrite) >= 0.5 else { return }
        lastWrite = now
        metrics.updatedAt = now
        ProbeStore.save(metrics)
    }
}
