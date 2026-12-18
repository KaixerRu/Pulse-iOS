import UIKit
import WebKit
import SafariServices

@MainActor
final class PulseViewController: UIViewController, WKNavigationDelegate, WKUIDelegate {
    private let web: WKWebView
    private let depth: Int
    private lazy var downloads = Downloads(owner: self)
    private let cover = UIView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private let message = UILabel()
    private let retryButton = UIButton(type: .system)
    private let backButton = UIButton(type: .system)
    private var retryURL = PulsePolicy.home
    private var showingError = false
    private var automaticRetry = true
    private var pendingRetry: Task<Void, Never>?

    init(configuration: WKWebViewConfiguration? = nil, depth: Int = 0) {
        let config = configuration ?? WKWebViewConfiguration()
        if configuration == nil {
            config.websiteDataStore = .default()
            config.preferences.javaScriptCanOpenWindowsAutomatically = false
            config.allowsInlineMediaPlayback = true
            config.defaultWebpagePreferences.preferredContentMode = .mobile
            // Hide the website's app installer in the installed app, without a native JS bridge.
            config.userContentController.addUserScript(WKUserScript(source: """
                if (location.origin === 'https://pulse-track.ru') {
                    const style = document.createElement('style');
                    style.textContent = '[data-testid="auth-download"]{display:none!important}';
                    document.head.appendChild(style);
                }
                """, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
        }
        self.depth = depth
        web = WKWebView(frame: .zero, configuration: config)
        super.init(nibName: nil, bundle: nil)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.scrollView.contentInsetAdjustmentBehavior = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        let page = UIColor(red: 244/255, green: 245/255, blue: 242/255, alpha: 1)
        view.backgroundColor = page
        web.underPageBackgroundColor = page
        web.isOpaque = false
        web.backgroundColor = page
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        let bounds = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: bounds.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: bounds.trailingAnchor),
            web.topAnchor.constraint(equalTo: bounds.topAnchor),
            web.bottomAnchor.constraint(equalTo: bounds.bottomAnchor)
        ])
        if depth > 0 {
            navigationItem.title = "Пульс"
            navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close,
                                                                  target: self, action: #selector(closeTab))
        }
        makeCover()
        if depth == 0 { openPage() } else { setLoading() }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        cover.isHidden ? .darkContent : .lightContent
    }

    private func makeCover() {
        cover.translatesAutoresizingMaskIntoConstraints = false
        cover.backgroundColor = UIColor(named: "LaunchBackground")
        view.addSubview(cover)
        let logo = UIImageView(image: UIImage(named: "LaunchLogo"))
        logo.contentMode = .scaleAspectFit
        logo.isAccessibilityElement = true
        logo.accessibilityLabel = "Пульс"
        spinner.color = .white
        message.textColor = .white
        message.textAlignment = .center
        message.font = .preferredFont(forTextStyle: .body)
        message.adjustsFontForContentSizeCategory = true
        message.numberOfLines = 0

        var button = UIButton.Configuration.filled()
        button.title = "Повторить"
        button.image = UIImage(systemName: "arrow.clockwise")
        button.imagePadding = 8
        button.baseForegroundColor = UIColor(named: "AccentColor")
        button.baseBackgroundColor = .white
        button.cornerStyle = .capsule
        button.contentInsets = .init(top: 13, leading: 25, bottom: 13, trailing: 25)
        retryButton.configuration = button
        retryButton.addTarget(self, action: #selector(retry), for: .touchUpInside)
        backButton.setTitle("Назад", for: .normal)
        backButton.setTitleColor(.white, for: .normal)
        backButton.addTarget(self, action: #selector(back), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [logo, spinner, message, retryButton, backButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        cover.addSubview(stack)
        let safe = cover.safeAreaLayoutGuide
        let height = logo.heightAnchor.constraint(equalToConstant: 106)
        height.priority = .defaultHigh
        logo.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        NSLayoutConstraint.activate([
            cover.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            cover.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            cover.topAnchor.constraint(equalTo: view.topAnchor),
            cover.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -42),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 336),
            stack.heightAnchor.constraint(lessThanOrEqualTo: safe.heightAnchor, constant: -8),
            logo.widthAnchor.constraint(equalToConstant: 106), height
        ])
    }

    private func setLoading() {
        showingError = false
        cover.isHidden = false
        retryButton.isHidden = true
        backButton.isHidden = true
        message.isHidden = true
        spinner.startAnimating()
        setNeedsStatusBarAppearanceUpdate()
    }

    private func openPage() {
        pendingRetry?.cancel()
        setLoading()
        web.load(URLRequest(url: retryURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 22))
    }

    @objc private func closeTab() { dismiss(animated: true) }

    @objc private func retry() {
        automaticRetry = true
        openPage()
    }

    @objc private func back() {
        guard web.canGoBack else { return }
        setLoading()
        web.goBack()
    }

    private func failure(_ text: String) {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--check-entry") {
            reportProbe("PULSE_CONNECTION_SCREEN")
        }
        #endif
        pendingRetry?.cancel()
        showingError = true
        cover.isHidden = false
        spinner.stopAnimating()
        message.text = text
        message.isHidden = false
        retryButton.isHidden = false
        backButton.isHidden = !web.canGoBack
        setNeedsStatusBarAppearanceUpdate()
        UIAccessibility.post(notification: .screenChanged, argument: message)
    }

    private func handle(_ error: Error) {
        let issue = error as NSError
        if issue.domain == NSURLErrorDomain && issue.code == NSURLErrorCancelled { return }
        if issue.domain == "WebKitErrorDomain" && issue.code == 102 { return }
        // Retry only the initial GET. Never replay a form submission or bypass TLS validation.
        let transient: [URLError.Code] = [.timedOut, .networkConnectionLost, .cannotConnectToHost, .secureConnectionFailed]
        if automaticRetry && depth == 0 && retryURL == PulsePolicy.home && !cover.isHidden,
           let urlError = error as? URLError, transient.contains(urlError.code) {
            automaticRetry = false
            pendingRetry = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 900_000_000)
                guard !Task.isCancelled else { return }
                self?.openPage()
            }
            return
        }
        failure("Не удалось открыть Пульс.\nПроверь подключение к интернету и попробуй ещё раз.")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failure("Вкладка была закрыта системой.\nОткрой её ещё раз.")
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard PulsePolicy.isTrusted(webView.url), !showingError else { return }
        pendingRetry?.cancel()
        automaticRetry = false
        cover.isHidden = true
        setNeedsStatusBarAppearanceUpdate()
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--check-entry") {
            probeEntry(attempts: 20)
        }
        #endif
    }

    #if DEBUG && targetEnvironment(simulator)
    // The host reads only this status from the disposable simulator's data container.
    private func reportProbe(_ value: String) {
        let container = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let target = container.appendingPathComponent("Library/Caches/entry-status.txt")
        try? value.write(to: target, atomically: true, encoding: .utf8)
    }

    private func probeEntry(attempts: Int) {
        let query = "Boolean(document.querySelector('form input[type=password]') && document.querySelector('form button[type=submit]'))"
        web.evaluateJavaScript(query) { [weak self] value, _ in
            if value as? Bool == true {
                self?.reportProbe("PULSE_FORM_READY")
            } else if attempts > 1 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    self?.probeEntry(attempts: attempts - 1)
                }
            } else {
                self?.reportProbe("PULSE_PAGE_WITHOUT_FORM")
            }
        }
    }
    #endif

    private func trustedFrame(_ frame: WKFrameInfo) -> Bool {
        let origin = frame.securityOrigin
        return frame.isMainFrame && origin.protocol == "https" && origin.host.lowercased() == "pulse-track.ru"
            && (origin.port == 0 || origin.port == 443)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let fromPulse = PulsePolicy.isTrusted(webView.url) && trustedFrame(action.sourceFrame)
        if action.shouldPerformDownload && fromPulse {
            if url.scheme == "data" {
                decisionHandler(.cancel)
                downloads.exportTemplate(url)
                return
            }
            if PulsePolicy.canDownload(url) {
                decisionHandler(.download)
                return
            }
        }
        if url.absoluteString == "about:blank" && (depth > 0 || (action.targetFrame == nil && fromPulse)) {
            decisionHandler(.allow)
            return
        }
        if PulsePolicy.isTrusted(url) {
            if url.path == "/api/v1/guide.pdf" && fromPulse {
                decisionHandler(.download)
                return
            }
            if action.targetFrame?.isMainFrame == true {
                if action.request.httpMethod == "GET" { retryURL = url }
                showingError = false
            }
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
        if fromPulse && action.navigationType == .linkActivated && action.targetFrame?.isMainFrame != false,
           PulsePolicy.isExternal(url), presentedViewController == nil {
            present(SFSafariViewController(url: url), animated: true)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let url = response.response.url
        if depth > 0 && url?.absoluteString == "about:blank" { decisionHandler(.allow); return }
        guard PulsePolicy.isTrusted(url) else { decisionHandler(.cancel); return }
        if response.isForMainFrame, let http = response.response as? HTTPURLResponse {
            if http.statusCode >= 400 {
                decisionHandler(.cancel)
                failure("Не удалось открыть страницу.\nПопробуй ещё раз чуть позже.")
                return
            }
            if !response.canShowMIMEType ||
                http.value(forHTTPHeaderField: "Content-Disposition")?.lowercased().hasPrefix("attachment") == true {
                decisionHandler(.download)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        downloads.attach(download)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        downloads.attach(download)
    }

    // HR opens about:blank first and assigns a separate demo session before navigating it.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard depth < 3, presentedViewController == nil, action.targetFrame == nil,
              trustedFrame(action.sourceFrame), PulsePolicy.isTrusted(webView.url),
              let url = action.request.url else { return nil }
        if PulsePolicy.isExternal(url), action.navigationType == .linkActivated {
            present(SFSafariViewController(url: url), animated: true)
            return nil
        }
        guard url.absoluteString == "about:blank" || PulsePolicy.isTrusted(url) else { return nil }
        let child = PulseViewController(configuration: configuration, depth: depth + 1)
        let navigation = UINavigationController(rootViewController: child)
        navigation.modalPresentationStyle = .fullScreen
        present(navigation, animated: true)
        return child.web
    }

    func webViewDidClose(_ webView: WKWebView) {
        if depth > 0 { closeTab() }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        guard type == .microphone, trustedFrame(frame), PulsePolicy.isTrusted(webView.url),
              origin.protocol == "https", origin.host.lowercased() == "pulse-track.ru",
              origin.port == 0 || origin.port == 443, viewIfLoaded?.window != nil,
              presentedViewController == nil else {
            decisionHandler(.deny)
            return
        }
        decisionHandler(.prompt)
    }
}
