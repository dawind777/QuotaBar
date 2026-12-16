import Foundation

extension URLSession {
    func syncData(for request: URLRequest, timeout: TimeInterval = 30) throws -> (Data, HTTPURLResponse) {
        var box: Result<(Data, URLResponse), Error>?
        let sema = DispatchSemaphore(value: 0)
        let task = dataTask(with: request) { data, response, error in
            if let error {
                box = .failure(error)
            } else if let data, let response {
                box = .success((data, response))
            } else {
                box = .failure(AppError.network(L10n.t("error.emptyResponse")))
            }
            sema.signal()
        }
        task.resume()
        if sema.wait(timeout: .now() + timeout) == .timedOut {
            task.cancel()
            throw AppError.network(L10n.t("error.timeout"))
        }
        switch box {
        case .success(let pair):
            guard let http = pair.1 as? HTTPURLResponse else {
                throw AppError.network(L10n.t("error.invalidResponse"))
            }
            return (pair.0, http)
        case .failure(let error):
            throw error
        case .none:
            throw AppError.network(L10n.t("error.noResponse"))
        }
    }
}

enum ISODates {
    static func parse(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: raw) { return date }
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: raw) { return date }
        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX"
        return fallback.date(from: raw)
    }
}
