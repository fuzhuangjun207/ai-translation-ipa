import SwiftUI
import UIKit

/// In-app live translation container (target layout from user screenshot):
/// platform buttons -> live picture INSIDE this app (WKWebView) ->
/// original + translated subtitles below the picture.
/// Honesty rules: no fake subtitles. Until system audio (.audioApp)
/// reaches ASR on a real device, subtitle areas show status only.
struct ContentView: View {
    @StateObject private var web = LiveWebModel()
    @State private var metrics = ProbeMetrics()
    @State private var fontSize: Double = 20
    @State private var targetLanguage = "中文"
    private let timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                platformButtons
                liveArea
                subtitleArea
                controls
                captureSection
                metricsSection
                Text("说明：直播画面在软件内打开，不跳转平台App。系统音频由广播扩展采集（麦克风关闭）；识别/翻译字幕需真机验证音频进入识别后才会显示，不用模拟字幕。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .onReceive(timer) { _ in
            if let loaded = ProbeStore.load() { metrics = loaded }
        }
    }

    private var header: some View {
        HStack {
            Text("AI翻译 · 直播间").font(.title3.bold())
            Spacer()
            Text(web.platform?.rawValue ?? "未选择")
                .font(.caption).padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.green.opacity(0.25)).clipShape(Capsule())
        }
    }

    private var platformButtons: some View {
        HStack(spacing: 10) {
            ForEach(LivePlatform.allCases) { p in
                Button {
                    web.open(p)
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: p.icon).font(.title2)
                        Text(p.rawValue).font(.subheadline.bold())
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(web.platform == p ? Color.blue.opacity(0.5)
                                                  : Color.white.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var liveArea: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(red: 0.10, green: 0.16, blue: 0.24))
                if web.platform == nil {
                    VStack(spacing: 8) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.largeTitle)
                        Text("直播画面播放区域").font(.headline)
                        Text("点上方平台，直播在软件内部打开").font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                LiveWebView(model: web)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .opacity(web.platform == nil ? 0 : 1)
            }
            .frame(height: 430)
            Text(web.status).font(.caption).foregroundStyle(.secondary)
            if !web.currentURL.isEmpty {
                Text(web.currentURL).font(.caption2).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            if !web.blockedScheme.isEmpty {
                Text("已拦截外部跳转：\(web.blockedScheme)://")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
    }

    private var subtitleArea: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("主播原声识别").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(audioState).font(.caption)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.green.opacity(0.25)).clipShape(Capsule())
            }
            Text(originalText).font(.system(size: fontSize))
            Divider().background(Color.white.opacity(0.3))
            Text("\(targetLanguage)翻译字幕").font(.subheadline).foregroundStyle(.blue)
            Text(translatedText).font(.system(size: fontSize + 2, weight: .semibold))
        }
        .padding()
        .background(Color(red: 0.08, green: 0.13, blue: 0.20))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var audioState: String {
        if metrics.appAudioBuffers > 0 && metrics.peakRMSdBFS > -60 {
            return "已收到系统音频"
        }
        return "等待系统音频"
    }
    private var originalText: String {
        metrics.appAudioBuffers > 0
            ? "已收到直播系统音频（\(metrics.appAudioBuffers) 缓冲），识别接入后在此显示原文。"
            : "尚未收到直播声音。先在上方进入直播间，再启动下方系统音频采集。"
    }
    private var translatedText: String {
        "翻译字幕将在识别结果产生后同步显示（当前不显示模拟字幕）。"
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button("返回") { web.goBack() }
                Button("刷新") { web.reload() }
                Button("暂停") { web.pauseVideos() }
                Button("继续") { web.resumeVideos() }
                Button("停止") { web.stop() }
            }
            .buttonStyle(.bordered)
            HStack {
                Text("目标语言")
                Picker("目标语言", selection: $targetLanguage) {
                    ForEach(["中文", "英文", "日语", "韩语"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented)
            }
            HStack {
                Text("字号")
                Slider(value: $fontSize, in: 14...32, step: 1)
                Text("\(Int(fontSize))")
            }
            ShareLink(item: exportText) {
                Label("导出字幕/采集记录 TXT", systemImage: "square.and.arrow.up")
            }
        }
    }

    private var exportText: String {
        """
        AI翻译直播间记录
        平台：\(web.platform?.rawValue ?? "未选择")
        页面：\(web.currentURL)
        状态：\(web.status)
        系统音频缓冲：\(metrics.appAudioBuffers)，字节：\(metrics.appAudioBytes)
        PCM写入共享容器字节：\(metrics.pcmBytesWritten)
        峰值RMS：\(String(format: "%.1f", metrics.peakRMSdBFS)) dBFS
        麦克风缓冲（应为0）：\(metrics.micBuffersDiscarded)
        原文：\(originalText)
        译文：\(translatedText)
        """
    }

    private var captureSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("系统音频采集（ReplayKit 广播）").font(.headline)
            Text("点下方系统按钮，选择「直播音频探针」，麦克风保持关闭。直播画面继续在本软件内播放，不要切到平台App。")
                .font(.footnote).foregroundStyle(.secondary)
            BroadcastPickerView().frame(height: 52)
        }
        .padding()
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var metricsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("音频证据（不是麦克风）").font(.headline)
            row("来源", metrics.source)
            row("系统音频缓冲数", "\(metrics.appAudioBuffers)")
            row("系统音频字节", "\(metrics.appAudioBytes)")
            row("PCM写入共享容器", "\(metrics.pcmBytesWritten) 字节")
            row("采样率 / 声道", "\(Int(metrics.sampleRate)) Hz / \(metrics.channels)")
            row("峰值 RMS", String(format: "%.1f dBFS", metrics.peakRMSdBFS))
            row("麦克风缓冲（应为 0）", "\(metrics.micBuffersDiscarded)")
            row("状态", metrics.note)
        }
        .padding()
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title); Spacer(); Text(value).foregroundStyle(.secondary) }
            .font(.subheadline)
    }
}
