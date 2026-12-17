import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("OllamaStatus")
struct OllamaStatusTests {

    private func d(_ s: String) -> Data { Data(s.utf8) }

    @Test func versionIsReadFromTheVersionEndpoint() {
        #expect(OllamaParser.version(d(#"{"version":"0.5.7"}"#)) == "0.5.7")
        #expect(OllamaParser.version(d("<html>")) == nil)
        #expect(OllamaParser.version(d(#"{"other":1}"#)) == nil)
    }

    private let ps = """
    { "models": [
      { "name": "llama3.2:3b", "model": "llama3.2:3b", "size": 4000000000, "size_vram": 4000000000,
        "expires_at": "2026-12-12T20:30:00.5-06:00",
        "details": { "parameter_size": "3.2B", "quantization_level": "Q4_K_M" } },
      { "name": "qwen2.5:14b", "size": 10000000000, "size_vram": 2500000000,
        "details": { "parameter_size": "14.8B" } } ] }
    """

    @Test func loadedModelsListNameSizeAndDetails() throws {
        let models = try #require(OllamaParser.loadedModels(d(ps)))
        #expect(models.count == 2)
        #expect(models[0].name == "llama3.2:3b")
        #expect(models[0].sizeBytes == 4_000_000_000)
        #expect(models[0].parameterSize == "3.2B")
        #expect(models[0].quantization == "Q4_K_M")
        #expect(models[0].expiresAt != nil)
        #expect(models[1].quantization == nil)
        #expect(models[1].expiresAt == nil)
    }

    @Test func gpuShareIsTheFractionHeldInVideoMemory() throws {
        let models = try #require(OllamaParser.loadedModels(d(ps)))
        #expect(models[0].gpuFraction == 1)
        #expect(models[1].gpuFraction == 0.25)
    }

    @Test func nothingLoadedIsAnEmptyListNotAFailure() {
        #expect(OllamaParser.loadedModels(d(#"{"models":[]}"#))?.isEmpty == true)
        #expect(OllamaParser.loadedModels(d("nope")) == nil)
    }

    @Test func installedModelsAreCountedAndTheirSizesAdded() throws {
        let tags = #"{"models":[{"name":"a","size":1000},{"name":"b","size":2500}]}"#
        let i = try #require(OllamaParser.installed(d(tags)))
        #expect(i.count == 2)
        #expect(i.totalBytes == 3500)
        #expect(OllamaParser.installed(d("nope")) == nil)
    }

    @Test func unloadTimeReadsAsMinutesLeft() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(OllamaLoadedModel.unload(expiresAt: now.addingTimeInterval(4 * 60 + 20), now: now) == .inMinutes(5))
        #expect(OllamaLoadedModel.unload(expiresAt: now.addingTimeInterval(30), now: now) == .underMinute)
        #expect(OllamaLoadedModel.unload(expiresAt: now.addingTimeInterval(-5), now: now) == .unloading)
        #expect(OllamaLoadedModel.unload(expiresAt: nil, now: now) == nil)
    }

    @Test func aFarFutureExpiryMeansStaysLoaded() {
        // Ollama reports "keep forever" as a date years away.
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(OllamaLoadedModel.unload(expiresAt: now.addingTimeInterval(86_400 * 365 * 5), now: now) == .staysLoaded)
    }

    @Test func baseURLIsBuiltFromHostAndPort() {
        #expect(OllamaParser.baseURL(host: "127.0.0.1", port: 11434)?.absoluteString == "http://127.0.0.1:11434")
        #expect(OllamaParser.baseURL(host: " localhost ", port: 8080)?.absoluteString == "http://localhost:8080")
        #expect(OllamaParser.baseURL(host: "", port: 11434) == nil)
        #expect(OllamaParser.baseURL(host: "a b", port: 11434) == nil)
        #expect(OllamaParser.baseURL(host: "localhost", port: 0) == nil)
    }

    // MARK: Captured from a real Ollama 0.40.21 (llama3.2:1b)

    /// `/api/ps` right after a prompt with the default keep-alive. The expiry has
    /// six fractional digits and a numeric offset.
    private let realPs = #"""
    {"models":[{"name":"llama3.2:1b","model":"llama3.2:1b","size":2588346941,"digest":"baf6a787fdffd633537aa2eb51cfd54cb93ff08e28040095462bb63daf552878","details":{"parent_model":"","format":"gguf","family":"llama","families":["llama"],"parameter_size":"1.2B","quantization_level":"Q8_0"},"expires_at":"2026-12-16T22:15:59.265983-06:00","size_vram":2588346941,"context_length":32768,"runner":"llamacpp"}]}
    """#

    /// `/api/ps` after a request with `keep_alive: -1`: the expiry is the year
    /// 2319, with nine fractional digits.
    private let realPsForever = #"""
    {"models":[{"name":"llama3.2:1b","model":"llama3.2:1b","size":2588346941,"digest":"baf6a787fdffd633537aa2eb51cfd54cb93ff08e28040095462bb63daf552878","details":{"parent_model":"","format":"gguf","family":"llama","families":["llama"],"parameter_size":"1.2B","quantization_level":"Q8_0"},"expires_at":"2319-03-28T21:58:16.255620807-06:00","size_vram":2588346941,"context_length":32768,"runner":"llamacpp"}]}
    """#

    /// `/api/tags` for the same install (`modified_at` has nine fractional digits).
    private let realTags = #"""
    {"models":[{"name":"llama3.2:1b","model":"llama3.2:1b","modified_at":"2026-12-16T22:10:51.792398923-06:00","size":1321098329,"digest":"baf6a787fdffd633537aa2eb51cfd54cb93ff08e28040095462bb63daf552878","details":{"parent_model":"","format":"gguf","family":"llama","families":["llama"],"parameter_size":"1.2B","quantization_level":"Q8_0","context_length":131072,"embedding_length":2048,"runner":"ggml"},"capabilities":["completion","tools"]}]}
    """#

    @Test func realLoadedModelIsRead() throws {
        let m = try #require(OllamaParser.loadedModels(d(realPs))).first
        #expect(m?.name == "llama3.2:1b")
        #expect(m?.sizeBytes == 2_588_346_941)
        #expect(m?.vramBytes == 2_588_346_941)
        #expect(m?.parameterSize == "1.2B")
        #expect(m?.quantization == "Q8_0")
        #expect(m?.expiresAt != nil)
        #expect(m?.gpuFraction == 1)
    }

    @Test func realKeepForeverExpiryParsesAndReadsAsStaysLoaded() throws {
        let m = try #require(OllamaParser.loadedModels(d(realPsForever))).first
        let expiry = try #require(m?.expiresAt)
        #expect(OllamaLoadedModel.unload(expiresAt: expiry, now: Date()) == .staysLoaded)
    }

    @Test func realTagsAreCounted() throws {
        let i = try #require(OllamaParser.installed(d(realTags)))
        #expect(i.count == 1)
        #expect(i.totalBytes == 1_321_098_329)
    }

    @Test func realIdleServerIsAnEmptyList() throws {
        #expect(try #require(OllamaParser.loadedModels(d(#"{"models":[]}"#))).isEmpty)
    }
}
