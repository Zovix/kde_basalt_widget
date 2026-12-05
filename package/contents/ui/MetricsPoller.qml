import QtQuick

// Polls GET http://127.0.0.1:<port>/metrics and turns the JSON into
// display-ready strings. Kept separate from main.qml so it can be exercised
// outside of Plasma (see tests/poll.sh in the repo, or any QQmlEngine).
QtObject {
    id: poller

    // ---- inputs ----
    property int port: 8080
    property int interval: 2000
    property bool polling: true

    // ---- outputs ----
    property bool serverReachable: false
    property string modelName: ""
    // Footer fields for the hover tooltip: "Basalt <version>" and the
    // configured context size as a display string ("" when unknown).
    property string engineInfo: ""
    property string contextText: ""
    property string statusText: "Checking…"
    property string prefillText: "—"
    property string decodeText: "—"
    property int queuedRequests: 0
    property string lastError: ""

    function formatRate(value) {
        if (value === null || value === undefined || isNaN(value)) {
            return "—"
        }
        if (value >= 1000) {
            return (value / 1000).toFixed(1) + "k t/s"
        }
        return Math.round(value) + " t/s"
    }

    function markUnreachable(message) {
        poller.serverReachable = false
        poller.modelName = ""
        poller.engineInfo = ""
        poller.contextText = ""
        poller.queuedRequests = 0
        poller.statusText = "Stopped"
        poller.lastError = message
    }

    function applyMetrics(data) {
        poller.serverReachable = true
        poller.lastError = ""
        poller.modelName = (data.engine && data.engine.model) || "Basalt"

        // Footer: "Basalt <version>" (engine.engine and engine.version both
        // carry it on current servers) + context size as a display string.
        var version = data.engine && (data.engine.engine || data.engine.version)
        poller.engineInfo = version ? ("Basalt " + version) : ""
        var ctx = data.engine && (data.engine.max_context || data.engine.context)
        poller.contextText = (typeof ctx === "number" && ctx > 0) ? String(ctx) : ""

        var live = data.live || {}
        var requests = data.requests || []
        var newest = requests.length > 0 ? requests[0] : null

        var decode = live.tok_s
        var prefill = live.prefill_tok_s_mean

        // No live generation: fall back to the most recent request's rates.
        if ((decode === null || decode === undefined) && newest && newest.decode_tok_s != null) {
            decode = newest.decode_tok_s
        }
        if ((prefill === null || prefill === undefined) && newest
                && newest.prompt_ms && newest.prompt_ms > 0
                && newest.prompt_tokens != null && newest.reused != null) {
            prefill = Math.max(0, newest.prompt_tokens - newest.reused) / (newest.prompt_ms / 1000.0)
        }

        poller.decodeText = poller.formatRate(decode)
        poller.prefillText = poller.formatRate(prefill)
        poller.queuedRequests = live.queued || 0
        poller.statusText = (live.state === "idle") ? "Idle" : (live.phase || live.state || "Running")
    }

    function poll() {
        var xhr = new XMLHttpRequest()
        xhr.open("GET", "http://127.0.0.1:" + poller.port + "/metrics")
        xhr.setRequestHeader("Accept", "application/json")
        xhr.timeout = 3000
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== 4) {
                return
            }
            if (xhr.status !== 200) {
                // status 0 == connection refused / not serving
                poller.markUnreachable("HTTP " + xhr.status)
                return
            }
            var data
            try {
                data = JSON.parse(xhr.responseText)
            } catch (e) {
                poller.markUnreachable("invalid metrics JSON: " + e)
                return
            }
            poller.applyMetrics(data)
        }
        xhr.onerror = function () {
            poller.markUnreachable("network error")
        }
        xhr.ontimeout = function () {
            poller.markUnreachable("request timed out")
        }
        xhr.send()
    }

    // Declared as a property: a QtObject has no default property for children.
    property Timer timer: Timer {
        interval: poller.interval
        running: poller.polling
        repeat: true
        triggeredOnStart: true
        onTriggered: poller.poll()
    }
}
