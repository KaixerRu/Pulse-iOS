import UIKit
import WebKit

/// One export at a time. WebKit keeps the original response and credentials,
/// including for object URLs that do not exist outside the student's page.
@MainActor
final class Downloads: NSObject, WKDownloadDelegate {
    private weak var owner: UIViewController?
    private var active: WKDownload?
    private var observation: NSKeyValueObservation?
    private var file: URL?
    private let limit: Int64 = 24 * 1024 * 1024

    init(owner: UIViewController) {
        self.owner = owner
        super.init()
    }

    private func destination(_ filename: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory.appendingPathComponent(PulsePolicy.filename(filename), isDirectory: false)
    }

    func attach(_ download: WKDownload) {
        guard active == nil else {
            download.cancel { _ in }
            notice("Сначала дождись завершения текущей загрузки.")
            return
        }
        active = download
        download.delegate = self
        observation = download.progress.observe(\.completedUnitCount, options: [.new]) { [weak self, weak download] _, change in
            guard let count = change.newValue else { return }
            Task { @MainActor in
                guard let self, let download, download === self.active, count > self.limit else { return }
                self.reset()
                _ = await download.cancel()
                self.notice("Можно сохранить файл размером до 24 МБ.")
            }
        }
    }

    func download(_ download: WKDownload, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, decisionHandler: @escaping (WKDownload.RedirectPolicy) -> Void) {
        decisionHandler(PulsePolicy.isTrusted(request.url) ? .allow : .cancel)
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard download === active, PulsePolicy.canDownload(response.url),
              (200..<300).contains(status), response.expectedContentLength <= limit,
              let location = try? destination(suggestedFilename) else {
            if download === active { reset() }
            completionHandler(nil)
            notice(response.expectedContentLength > limit
                   ? "Можно сохранить файл размером до 24 МБ."
                   : "Не удалось получить файл из Пульса.")
            return
        }
        file = location
        completionHandler(location)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard download === active, let file else { return }
        reset()
        guard let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, Int64(size) <= limit else {
            discard(file)
            notice("Файл пуст или больше 24 МБ.")
            return
        }
        share(file)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        guard download === active else { return }
        reset()
        notice("Скачивание прервалось. Попробуй ещё раз.")
    }

    // The test import page links to this fixed inline CSV. Never open arbitrary data: URLs.
    func exportTemplate(_ url: URL) {
        let prefix = "data:text/csv;charset=utf-8,"
        let expected = "\u{FEFF}Логика;Числа\r\n;\r\n"
        guard url.absoluteString.utf8.count < 512, url.absoluteString.hasPrefix(prefix),
              url.absoluteString.dropFirst(prefix.count).removingPercentEncoding == expected else { return }
        do {
            let location = try destination("Баллы Пульса.csv")
            try Data(expected.utf8).write(to: location, options: .atomic)
            share(location)
        } catch { notice("Не удалось сохранить шаблон.") }
    }

    private func reset() {
        observation = nil
        file = nil
        active = nil
    }

    private func discard(_ location: URL) {
        // Only our disposable, private export copy. Never touch the chosen destination.
        try? FileManager.default.removeItem(at: location)
        try? FileManager.default.removeItem(at: location.deletingLastPathComponent())
    }

    private func share(_ location: URL) {
        guard let owner, owner.viewIfLoaded?.window != nil, owner.presentedViewController == nil else {
            discard(location)
            return
        }
        let sheet = UIActivityViewController(activityItems: [location], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = owner.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: owner.view.bounds.midX,
                                                                y: owner.view.bounds.midY, width: 1, height: 1)
        sheet.completionWithItemsHandler = { [self] _, _, _, _ in discard(location) }
        owner.present(sheet, animated: true)
    }

    private func notice(_ message: String) {
        guard let owner, owner.viewIfLoaded?.window != nil, owner.presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Скачивание", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .default))
        owner.present(alert, animated: true)
    }
}
