import SwiftUI
import WebKit

/// A small web browser (shown full screen), opened on a DuckDuckGo search for the game. Files that are downloaded in it
/// (installer or ZIP archive) are handed to `onDownloaded`, which imports them.
struct WebSearchView: View {
    var onDownloaded: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var browser = WebBrowser()

    var body: some View {
        NavigationStack {
            WebViewHost(webView: browser.webView)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .bottom) { downloadBanner }
                .navigationTitle("Search the Web")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button("Back", systemImage: "chevron.backward") { browser.webView.goBack() }
                            .disabled(!browser.canGoBack)
                        Button("Forward", systemImage: "chevron.forward") { browser.webView.goForward() }
                            .disabled(!browser.canGoForward)
                        Button("Reload", systemImage: "arrow.clockwise") { browser.webView.reload() }
                    }
                }
        }
        .onAppear { browser.onDownloaded = onDownloaded }
        .onDisappear { browser.shutdown() }
    }

    @ViewBuilder
    private var downloadBanner: some View {
        if let name = browser.downloadName {
            HStack(spacing: 12) {
                ProgressView(value: browser.downloadProgress) {
                    Text(name).lineLimit(1)
                }
                Button("Cancel", role: .cancel) { browser.cancelDownload() }
                    .buttonStyle(.glass)
            }
            .padding(16)
            .glassEffect(in: .rect(cornerRadius: 24))
            .padding()
        } else if let message = browser.message {
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
                .multilineTextAlignment(.leading)
                .padding(16)
                .glassEffect(in: .rect(cornerRadius: 24))
                .padding()
        }
    }
}

/// Shows an existing `WKWebView`.
private struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> WKWebView { webView }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// The web view and its download handling. Anything the web view cannot show (an installer, a ZIP archive) or the
/// server marks as an attachment is downloaded into a temporary folder.
@Observable
final class WebBrowser: NSObject, WKNavigationDelegate, WKDownloadDelegate {
    static let searchURL: URL = {
        var components = URLComponents(string: "https://duckduckgo.com/")!
        components.queryItems = [URLQueryItem(name: "q", value: "The Settlers II Gold Edition")]
        return components.url!
    }()

    @ObservationIgnored let webView: WKWebView
    @ObservationIgnored var onDownloaded: ((URL) -> Void)?

    var canGoBack = false
    var canGoForward = false
    /// Name and progress of the running download
    var downloadName: String?
    var downloadProgress: Double?
    /// Problem or hint to show to the user, e.g. a failed download
    var message: String?

    @ObservationIgnored private var download: WKDownload?
    @ObservationIgnored private var destination: URL?
    @ObservationIgnored private var progressObservation: NSKeyValueObservation?

    override init() {
        let configuration = WKWebViewConfiguration()
        // Nothing of this browsing (cookies, history) is kept
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: Self.searchURL))
    }

    /// Ends everything the web view still does (page, scripts, loading, download), so nothing of it is left running
    /// when the game starts and takes over the main thread.
    func shutdown() {
        cancelDownload()
        onDownloaded = nil
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.loadHTMLString("", baseURL: nil)
    }

    func cancelDownload() {
        download?.cancel { _ in }
        finishDownload(removingFile: true)
    }

    private func updateNavigationState() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        navigationAction.shouldPerformDownload ? .download : .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let disposition = (navigationResponse.response as? HTTPURLResponse)?
            .value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        return navigationResponse.canShowMIMEType && !disposition.hasPrefix("attachment") ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        start(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        start(download)
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) { updateNavigationState() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { updateNavigationState() }

    // MARK: WKDownloadDelegate

    private func start(_ download: WKDownload) {
        self.download?.cancel { _ in }
        self.download = download
        download.delegate = self
        message = nil
        downloadName = String(localized: "Download")
        downloadProgress = nil
        progressObservation = download.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
            let fraction = progress.fractionCompleted
            Task { @MainActor [weak self] in self?.downloadProgress = fraction }
        }
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let name = URL(filePath: suggestedFilename).lastPathComponent
        let folder = FileManager.default.temporaryDirectory.appending(path: "web-download-\(UUID().uuidString)",
                                                                       directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            message = String(localized: "The download could not be saved.")
            return nil
        }
        let file = folder.appending(path: ["", ".", ".."].contains(name) ? "download" : name)
        destination = file
        downloadName = file.lastPathComponent
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = destination else { return }
        // The kind of file is recognised by its content later, here only files that can be an installer or an archive
        // are taken over
        let isCandidate = ["exe", "zip"].contains(file.pathExtension.lowercased()) || ZipArchive.looksLikeZip(file)
        finishDownload(removingFile: !isCandidate)
        if isCandidate {
            onDownloaded?(file)
        } else {
            message = String(localized: "“\(file.lastPathComponent)” is neither an installer nor a ZIP archive and will not be imported.")
        }
    }

    func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        let cancelled = (error as NSError).code == NSURLErrorCancelled
        finishDownload(removingFile: true)
        if !cancelled {
            message = String(localized: "The download failed: \(error.localizedDescription)")
        }
    }

    /// Resets the download state; the file stays only if it is to be imported.
    private func finishDownload(removingFile: Bool) {
        if removingFile, let destination {
            try? FileManager.default.removeItem(at: destination.deletingLastPathComponent())
        }
        progressObservation = nil
        download = nil
        destination = nil
        downloadName = nil
        downloadProgress = nil
    }
}
