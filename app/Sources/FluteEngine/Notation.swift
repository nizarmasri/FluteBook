import Foundation
import VerovioCore
import VerovioToolkit

/// Verovio logs warnings to stderr; keep them in its buffer instead (readable via `log`).
private let quietVerovio: Void = { enableLogToBuffer(true) }()

/// Thin, typed wrapper over Verovio. One instance per score view; not thread-safe.
public final class NotationEngine {
    public let toolkit: VerovioToolkit

    public init() {
        _ = quietVerovio
        let path = VerovioResources.bundle.resourceURL!.appendingPathComponent("data").path
        toolkit = VerovioToolkit(path)
    }

    public var version: String { toolkit.getVersion() }

    @discardableResult
    public func setOptions(_ options: [String: Any]) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: options),
              let json = String(data: data, encoding: .utf8) else { return false }
        return toolkit.setOptions(json)
    }

    public func load(_ data: String) -> Bool { toolkit.loadData(data) }
    public var pageCount: Int { toolkit.getPageCount() }
    public func svg(page: Int) -> String { toolkit.renderToSVG(page, false) }
    public func timemapJSON(includeMeasures: Bool = true, includeRests: Bool = false) -> String {
        toolkit.renderToTimemap("{\"includeMeasures\": \(includeMeasures), \"includeRests\": \(includeRests)}")
    }
    public func midiBase64() -> String { toolkit.renderToMIDI() }
    public func page(of elementID: String) -> Int { toolkit.getPageWithElement(elementID) }
    public func mei() -> String { toolkit.getMEI("{}") }
    public func redoLayout(_ options: [String: Any] = [:]) {
        let json = (try? JSONSerialization.data(withJSONObject: options)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        toolkit.redoLayout(json)
    }
    public var log: String { toolkit.getLog() }
}
