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
            check("poll reports unreachable on a dead port", dead.serverReachable === false, dead.serverReachable)
            check("dead port statusText is Stopped", dead.statusText === "Stopped", dead.statusText)
            check("dead port records lastError", dead.lastError.length > 0, dead.lastError)

            console.log(t.failures === 0 ? ("ALL PASS (" + t.checks + " checks)")
                                          : (t.failures + " FAILURES of " + t.checks))
            Qt.exit(t.failures === 0 ? 0 : 1)
        }
    }
}
