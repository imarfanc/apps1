import AppKit
import ImageIO
import UniformTypeIdentifiers

enum SwitcherBackgroundError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

/// Only normalized, app-owned PNG data is used by the switcher. No remote web assets.
@MainActor
final class AppSwitcherBackgroundStore {
    nonisolated static let maximumBytes = 25 * 1024 * 1024
    nonisolated static let maximumPixels = 2400
    let directory: URL
    private(set) var image: CGImage?
    private(set) var source = ""
    private(set) var loading = false
    var changed: (() -> Void)?
    private var download: SwitcherImageDownload?
    private let downloadConfiguration: URLSessionConfiguration?
    private var file: URL { directory.appendingPathComponent("background.plist") }
    var snapshot: SwitcherBackgroundSnapshot { .init(available: image != nil, source: source, loading: loading) }

    init(directory: URL? = nil, downloadConfiguration: URLSessionConfiguration? = nil) {
        self.downloadConfiguration = downloadConfiguration
        #if SELFTEST
        self.directory = directory ?? FileManager.default.temporaryDirectory.appendingPathComponent("switcher-background-\(UUID().uuidString)")
        #else
        self.directory = directory ?? AppStorage.supportDirectory.appendingPathComponent("AppSwitcher")
        if directory == nil { Self.moveLegacyFolder(to: self.directory) }
        #endif
        // One atomic file keeps image and source metadata in step across interrupted saves.
        if let data = try? Data(contentsOf: file),
           let record = try? PropertyListDecoder().decode(Record.self, from: data), let saved = Self.decode(record.png) {
            image = saved; source = record.source
        }
    }
    private struct Record: Codable { var png: Data; var source: String }
    /// Up to 1.6.0 the image lived in `AppPalette/`, App Switcher's old name.
    static func moveLegacyFolder(to directory: URL, manager: FileManager = .default) {
        let legacy = directory.deletingLastPathComponent().appendingPathComponent("AppPalette")
        guard manager.fileExists(atPath: legacy.path), !manager.fileExists(atPath: directory.path) else { return }
        try? manager.moveItem(at: legacy, to: directory)
    }
    /// Also checked for every redirect, on the URLSession delegate queue.
    nonisolated static func allows(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }
    nonisolated static func imageURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), allows(url) else { return nil }
        return url
    }
    /// ImageIO counts pixels rather than points, applies EXIF rotation, reads raster
    /// formats only, and downsamples while decoding instead of expanding the original.
    nonisolated static func normalizedPNG(_ data: Data) throws -> Data {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: maximumPixels] as CFDictionary
        let png = NSMutableData()
        guard data.count <= maximumBytes, let input = CGImageSourceCreateWithData(data as CFData, nil),
              let scaled = CGImageSourceCreateThumbnailAtIndex(input, 0, options),
              let output = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            throw SwitcherBackgroundError.message("Choose a valid image smaller than 25 MB.")
        }
        CGImageDestinationAddImage(output, scaled, nil)
        guard CGImageDestinationFinalize(output) else { throw SwitcherBackgroundError.message("Could not save this image.") }
        return png as Data
    }
    private nonisolated static func decode(_ png: Data) -> CGImage? {
        CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
    func save(_ data: Data, source: String) throws { try store(png: Self.normalizedPNG(data), source: source) }
    private func store(png: Data, source: String) throws {
        guard let normalized = Self.decode(png) else { throw SwitcherBackgroundError.message("Could not save this image.") }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try PropertyListEncoder().encode(Record(png: png, source: source)).write(to: file, options: .atomic)
        image = normalized; self.source = source; changed?()
    }
    func remove() throws {
        guard !loading else { throw SwitcherBackgroundError.message("Wait for the current image download.") }
        if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        image = nil; source = ""; changed?()
    }
    func load(url: URL, completion: @escaping (Result<Void, Error>) -> Void) {
        guard Self.allows(url) else { completion(.failure(SwitcherBackgroundError.message("Enter a valid HTTPS image URL."))); return }
        guard !loading else { completion(.failure(SwitcherBackgroundError.message("An image is already downloading."))); return }
        loading = true; changed?()
        let task = SwitcherImageDownload()
        download = task
        task.start(url: url, configuration: downloadConfiguration) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.loading = false; self.download = nil
                do {
                    try self.store(png: result.get(), source: url.absoluteString)
                    completion(.success(()))
                } catch { self.changed?(); completion(.failure(error)) }
            }
        }
    }
}

/// An ephemeral streaming download: stops at 25 MB and never sends saved cookies.
/// It hands back normalized PNG data, so decoding stays off the main thread.
private final class SwitcherImageDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var session: URLSession?
    private var bytes = Data()
    private var failure: Error?
    private var completion: ((Result<Data, Error>) -> Void)?
    func start(url: URL, configuration supplied: URLSessionConfiguration? = nil, completion: @escaping (Result<Data, Error>) -> Void) {
        self.completion = completion
        let configuration = supplied ?? URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30; configuration.timeoutIntervalForResource = 60
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        self.session = session; session.dataTask(with: url).resume()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let valid = request.url.map(AppSwitcherBackgroundStore.allows) == true
        if !valid { failure = SwitcherBackgroundError.message("The image redirected to an unsupported URL.") }
        completionHandler(valid ? request : nil)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode),
              response.expectedContentLength <= AppSwitcherBackgroundStore.maximumBytes else {
            failure = SwitcherBackgroundError.message("Could not download the image (maximum 25 MB).")
            completionHandler(.cancel); return
        }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard bytes.count + data.count <= AppSwitcherBackgroundStore.maximumBytes else {
            failure = SwitcherBackgroundError.message("Choose an image smaller than 25 MB."); dataTask.cancel(); return
        }
        bytes.append(data)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let result: Result<Data, Error> = (failure ?? error).map { .failure($0) } ?? Result { try AppSwitcherBackgroundStore.normalizedPNG(bytes) }
        let callback = completion; completion = nil
        session.finishTasksAndInvalidate(); self.session = nil
        DispatchQueue.main.async { callback?(result) }
    }
}
