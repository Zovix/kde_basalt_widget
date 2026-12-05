// Standalone test for package/contents/ui/MetricsPoller.qml.
//
// Run with tests/poller_test.sh (needs the Qt6 `qml` runtime + python3).
// Covers the pure-JS mapping (formatRate / applyMetrics) and both network
// paths: a fake /metrics server answering on port 18099, and a dead port.
// The widget must show real numbers when the server answers, and must never
// claim a stopped server is running.
import QtQuick
import "../package/contents/ui"

// Plain QtObject root: no window, so this runs headless in any QQmlEngine.
QtObject {
    id: t

    readonly property int livePort: 18099
    readonly property int deadPort: 18100
    property int checks: 0
    property int failures: 0

    function check(label, cond, actual) {
        t.checks++
        if (cond) {
            console.log("PASS  " + label)
        } else {
            t.failures++
            console.log("FAIL  " + label + "   got: " + actual)
        }
    }

    // no timer: driven by hand for the pure-JS checks
    property MetricsPoller unit: MetricsPoller {
        id: unit
        port: t.livePort
        polling: false
    }

    // polls the fake server
    property MetricsPoller net: MetricsPoller {
        id: net
        port: t.livePort
        interval: 500
    }

    // nothing listens here
    property MetricsPoller dead: MetricsPoller {
        id: dead
        port: t.deadPort
        interval: 500
    }

    Component.onCompleted: {
        // ---- formatRate() ----
        check("formatRate(1234) == '1.2k t/s'", unit.formatRate(1234) === "1.2k t/s", unit.formatRate(1234))
        check("formatRate(71.8) == '72 t/s'", unit.formatRate(71.8) === "72 t/s", unit.formatRate(71.8))
        check("formatRate(null) == '—'", unit.formatRate(null) === "—", unit.formatRate(null))
        check("formatRate(undefined) == '—'", unit.formatRate(undefined) === "—", unit.formatRate(undefined))

        // ---- applyMetrics(): live numbers win over the request history ----
        unit.applyMetrics({
            engine: { model: "TestModel" },
            live: { state: "generating", phase: "decoding", tok_s: 71.8, prefill_tok_s_mean: 1234, queued: 2 },
            requests: []
        })
        check("modelName from engine.model", unit.modelName === "TestModel", unit.modelName)
        check("statusText from live.phase", unit.statusText === "decoding", unit.statusText)
        check("decodeText from live.tok_s", unit.decodeText === "72 t/s", unit.decodeText)
        check("prefillText from live.prefill_tok_s_mean", unit.prefillText === "1.2k t/s", unit.prefillText)
        check("queuedRequests", unit.queuedRequests === 2, unit.queuedRequests)
        check("serverReachable", unit.serverReachable === true, unit.serverReachable)

        // ---- applyMetrics(): tooltip footer fields ----
        unit.applyMetrics({
            engine: { model: "TestModel", engine: "0.6.2", max_context: 262144 },
            live: { state: "idle", tok_s: null, prefill_tok_s_mean: null, queued: 0 },
            requests: []
        })
        check("engineInfo from engine.engine", unit.engineInfo === "Basalt 0.6.2", unit.engineInfo)
        check("contextText from engine.max_context", unit.contextText === "262144", unit.contextText)

        // version/context fallbacks: engine.version when engine.engine absent,
        // engine.context when max_context absent.
        unit.applyMetrics({
            engine: { model: "TestModel", version: "0.5.0", context: 32768 },
            live: { state: "idle", tok_s: null, prefill_tok_s_mean: null, queued: 0 },
            requests: []
        })
        check("engineInfo falls back to engine.version", unit.engineInfo === "Basalt 0.5.0", unit.engineInfo)
        check("contextText falls back to engine.context", unit.contextText === "32768", unit.contextText)

        // markUnreachable() must clear the footer fields along with the rest.
        unit.markUnreachable("test")
        check("markUnreachable clears engineInfo/contextText",
              unit.engineInfo === "" && unit.contextText === "",
              unit.engineInfo + "/" + unit.contextText)

        // ---- formatCount() / formatSeconds() ----
        check("formatCount(17945) == '17.9k'", unit.formatCount(17945) === "17.9k", unit.formatCount(17945))
        check("formatCount(305) == '305'", unit.formatCount(305) === "305", unit.formatCount(305))
        check("formatCount(null) == ''", unit.formatCount(null) === "", unit.formatCount(null))
        check("formatSeconds(0.27) == '270ms'", unit.formatSeconds(0.27) === "270ms", unit.formatSeconds(0.27))
        check("formatSeconds(1.4) == '1.4s'", unit.formatSeconds(1.4) === "1.4s", unit.formatSeconds(1.4))
        check("formatSeconds(12.3) == '12s'", unit.formatSeconds(12.3) === "12s", unit.formatSeconds(12.3))
        check("formatSeconds(null) == ''", unit.formatSeconds(null) === "", unit.formatSeconds(null))

        // ---- applyMetrics(): popup extras — quantisation, live stats, slots ----
        unit.applyMetrics({
            engine: { model: "TestModel", quant: "NVFP4" },
            live: { state: "generating", tok_s: 80, prefill_tok_s_mean: null, queued: 0,
                    prompt_tokens: 17945, generated: 1234, elapsed_s: 4.56,
                    slots: { total: 2, active: 1 } },
            requests: [{ ttft_s: 0.27, hit_rate: 0.925, output_tokens: 305 }]
        })
        check("quantText from engine.quant", unit.quantText === "NVFP4", unit.quantText)
        check("liveGenerating from non-idle live.state", unit.liveGenerating === true, unit.liveGenerating)
        check("livePromptText formatted", unit.livePromptText === "17.9k", unit.livePromptText)
        check("liveGeneratedText formatted", unit.liveGeneratedText === "1.2k", unit.liveGeneratedText)
        check("liveElapsedText formatted", unit.liveElapsedText === "4.6s", unit.liveElapsedText)
        check("slots from live.slots", unit.activeSlots === 1 && unit.totalSlots === 2,
              unit.activeSlots + "/" + unit.totalSlots)
        check("lastTtftText from requests[0].ttft_s", unit.lastTtftText === "270ms", unit.lastTtftText)
        check("lastHitRateText from requests[0].hit_rate", unit.lastHitRateText === "93%", unit.lastHitRateText)
        check("lastOutputText from requests[0].output_tokens", unit.lastOutputText === "305", unit.lastOutputText)

        // ---- applyMetrics(): spec-decode quality + bests + history size ----
        unit.applyMetrics({
            engine: { model: "TestModel" },
            live: { state: "idle", tok_s: null, prefill_tok_s_mean: null, queued: 0 },
            requests: [{ drafts_offered: 543, drafts_accepted: 371, draft_len: 2.31 }],
            best: { prefill: { tok_s: 10155.1 }, decode: { tok_s: 372.0 } }
        })
        check("draft acceptance = accepted/offered", unit.lastDraftAccText === "68%", unit.lastDraftAccText)
        check("draft length formatted", unit.lastDraftLenText === "2.3\u00d7", unit.lastDraftLenText)
        check("bestPrefillText from best.prefill.tok_s", unit.bestPrefillText === "10.2k t/s", unit.bestPrefillText)
        check("bestDecodeText from best.decode.tok_s", unit.bestDecodeText === "372 t/s", unit.bestDecodeText)
        check("requestCount from requests length", unit.requestCount === 1, unit.requestCount)

        // Missing best/draft fields must degrade to empty strings, not throw.
        unit.applyMetrics({ engine: { model: "TestModel" }, live: { state: "idle" }, requests: [] })
        check("missing best/draft fields clear to empty",
              unit.bestPrefillText === "" && unit.bestDecodeText === ""
                  && unit.lastDraftAccText === "" && unit.lastDraftLenText === ""
                  && unit.requestCount === 0,
              unit.bestPrefillText + "/" + unit.lastDraftAccText + "/" + unit.requestCount)

        // Back to idle: live strings clear, slots/singles degrade gracefully.
        unit.applyMetrics({
            engine: { model: "TestModel" },
            live: { state: "idle", tok_s: null, prefill_tok_s_mean: null, queued: 0,
                    prompt_tokens: null, generated: null, elapsed_s: null,
                    slots: { total: 1, active: 0 } },
            requests: []
        })
        check("idle clears liveGenerating and live strings",
              unit.liveGenerating === false && unit.livePromptText === ""
                  && unit.liveGeneratedText === "" && unit.liveElapsedText === "",
              unit.liveGenerating + "/" + unit.livePromptText)
        check("no request history clears last-request strings",
              unit.lastTtftText === "" && unit.lastHitRateText === ""
                  && unit.lastOutputText === "",
              unit.lastTtftText + "/" + unit.lastHitRateText)
        check("single-slot engine reports totalSlots 1", unit.totalSlots === 1, unit.totalSlots)

        // markUnreachable() must clear the popup extras too.
        unit.markUnreachable("test")
        check("markUnreachable clears popup extras",
              unit.quantText === "" && unit.liveGenerating === false
                  && unit.livePromptText === "" && unit.lastTtftText === ""
                  && unit.activeSlots === 0 && unit.totalSlots === 0,
              unit.quantText + "/" + unit.livePromptText + "/" + unit.lastTtftText)
        check("markUnreachable clears bests/drafts/requests",
              unit.bestPrefillText === "" && unit.bestDecodeText === ""
                  && unit.lastDraftAccText === "" && unit.lastDraftLenText === ""
                  && unit.requestCount === 0,
              unit.bestPrefillText + "/" + unit.lastDraftAccText + "/" + unit.requestCount)

        // ---- applyMetrics(): idle engine -> newest request's rates ----
        unit.applyMetrics({
            engine: { model: "TestModel" },
            live: { state: "idle", tok_s: null, prefill_tok_s_mean: null, queued: 0 },
            requests: [{ decode_tok_s: 40.0, prompt_tokens: 1000, reused: 0, prompt_ms: 500 }]
        })
        check("statusText 'Idle'", unit.statusText === "Idle", unit.statusText)
        check("decode falls back to requests[0].decode_tok_s", unit.decodeText === "40 t/s", unit.decodeText)
        check("prefill derived from (prompt-reused)/prompt_ms", unit.prefillText === "2.0k t/s", unit.prefillText)

        // ---- missing fields must not throw ----
        unit.applyMetrics({
            engine: { model: "TestModel", engine: "0.6.2", max_context: 262144 },
            live: { state: "idle", tok_s: null, prefill_tok_s_mean: null, queued: 0 },
            requests: []
        })
        unit.applyMetrics({})
        check("empty metrics object is tolerated", unit.modelName === "Basalt", unit.modelName)
        check("empty metrics clears engineInfo/contextText",
              unit.engineInfo === "" && unit.contextText === "",
              unit.engineInfo + "/" + unit.contextText)
        check("empty metrics clears popup extras",
              unit.quantText === "" && unit.liveGenerating === false
                  && unit.totalSlots === 0 && unit.lastTtftText === "",
              unit.quantText + "/" + unit.liveGenerating)
    }

    property Timer finale: Timer {
        interval: 2500
        running: true
        onTriggered: {
            check("poll reached the fake /metrics server", net.serverReachable === true, net.serverReachable)
            check("polled model name", net.modelName === "FixtureModel-9", net.modelName)
            check("polled status text", net.statusText === "Idle", net.statusText)
            // The fixture carries no engine.engine/version or context fields:
            // the footer fields must stay empty instead of guessing.
            check("polled footer fields empty when JSON lacks them",
                  net.engineInfo === "" && net.contextText === "",
                  net.engineInfo + "/" + net.contextText)
            // The fixture carries quant/slots/last-request fields:
            check("polled quantText", net.quantText === "NVFP4", net.quantText)
            check("polled slots", net.activeSlots === 1 && net.totalSlots === 2,
                  net.activeSlots + "/" + net.totalSlots)
            check("polled idle: liveGenerating false", net.liveGenerating === false, net.liveGenerating)
            check("polled TTFT", net.lastTtftText === "270ms", net.lastTtftText)
            check("polled hit rate", net.lastHitRateText === "93%", net.lastHitRateText)
            check("polled output tokens", net.lastOutputText === "305", net.lastOutputText)
            check("polled draft acceptance", net.lastDraftAccText === "68%", net.lastDraftAccText)
            check("polled draft length", net.lastDraftLenText === "2.3\u00d7", net.lastDraftLenText)
            check("polled best prefill", net.bestPrefillText === "10.2k t/s", net.bestPrefillText)
            check("polled best decode", net.bestDecodeText === "372 t/s", net.bestDecodeText)
            check("polled request count", net.requestCount === 1, net.requestCount)
            check("poll reports unreachable on a dead port", dead.serverReachable === false, dead.serverReachable)
            check("dead port statusText is Stopped", dead.statusText === "Stopped", dead.statusText)
            check("dead port records lastError", dead.lastError.length > 0, dead.lastError)

            console.log(t.failures === 0 ? ("ALL PASS (" + t.checks + " checks)")
                                          : (t.failures + " FAILURES of " + t.checks))
            Qt.exit(t.failures === 0 ? 0 : 1)
        }
    }
}
