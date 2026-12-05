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
    // Quantisation tag for the popup footer (e.g. "NVFP4"; "" when unknown).
    property string quantText: ""
    property string statusText: "Checking…"
    property string prefillText: "—"
    property string decodeText: "—"
    property int queuedRequests: 0
    // ---- popup-only extras (the tooltip keeps its current content) ----
    // Live request stats: meaningful only while a request is in flight
    // (liveGenerating); the strings are "" otherwise.
    property bool liveGenerating: false
    property string livePromptText: ""
    property string liveGeneratedText: ""
    property string liveElapsedText: ""
    // Newest completed request (requests[0]); "" when there is none yet.
    property string lastTtftText: ""
    property string lastHitRateText: ""
    property string lastOutputText: ""
    // Speculative-decode quality of the newest request: acceptance rate
    // (drafts_accepted/drafts_offered) and mean accepted draft length.
    property string lastDraftAccText: ""
    property string lastDraftLenText: ""
    // All-time bests from the server's `best` block ("" when unknown).
    property string bestPrefillText: ""
    property string bestDecodeText: ""
    // Number of requests in the server's history window.
    property int requestCount: 0
    // Slot occupancy from live.slots; totalSlots stays 0 when unknown.
    property int activeSlots: 0
    property int totalSlots: 0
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

    // "17945" -> "17.9k"; non-numbers -> "" (caller hides the row).
    function formatCount(value) {
        if (typeof value !== "number" || isNaN(value)) {
            return ""
        }
        if (value >= 1000) {
            return (value / 1000).toFixed(1) + "k"
        }
        return String(Math.round(value))
    }

    // Seconds to a short string: "270ms", "1.4s", "12s".
    function formatSeconds(value) {
        if (typeof value !== "number" || isNaN(value) || value < 0) {
            return ""
        }
        if (value < 1) {
            return Math.round(value * 1000) + "ms"
        }
        if (value < 10) {
            return value.toFixed(1) + "s"
        }
        return Math.round(value) + "s"
    }

    function markUnreachable(message) {
        poller.serverReachable = false
        poller.modelName = ""
        poller.engineInfo = ""
        poller.contextText = ""
        poller.quantText = ""
        poller.queuedRequests = 0
        poller.liveGenerating = false
        poller.livePromptText = ""
        poller.liveGeneratedText = ""
        poller.liveElapsedText = ""
        poller.lastTtftText = ""
        poller.lastHitRateText = ""
        poller.lastOutputText = ""
        poller.lastDraftAccText = ""
        poller.lastDraftLenText = ""
        poller.bestPrefillText = ""
        poller.bestDecodeText = ""
        poller.requestCount = 0
        poller.activeSlots = 0
        poller.totalSlots = 0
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
        var quant = data.engine && data.engine.quant
        poller.quantText = (typeof quant === "string" && quant.length > 0) ? quant : ""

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

        // ---- popup extras ----
        // Live request stats: only while the engine reports a non-idle state.
        poller.liveGenerating = (typeof live.state === "string" && live.state !== "idle")
        poller.livePromptText = poller.formatCount(live.prompt_tokens)
        poller.liveGeneratedText = poller.formatCount(live.generated)
        poller.liveElapsedText = poller.formatSeconds(live.elapsed_s)

        // Newest completed request, if the history carries one.
        var offered = newest ? newest.drafts_offered : null
        var accepted = newest ? newest.drafts_accepted : null
        if (newest) {
            poller.lastTtftText = poller.formatSeconds(newest.ttft_s)
            poller.lastHitRateText = (typeof newest.hit_rate === "number")
                ? Math.round(newest.hit_rate * 100) + "%" : ""
            poller.lastOutputText = poller.formatCount(newest.output_tokens)
            // Speculative decoding: acceptance = accepted/offered drafts.
            poller.lastDraftAccText = (typeof offered === "number" && offered > 0
                    && typeof accepted === "number")
                ? Math.round(accepted / offered * 100) + "%" : ""
            poller.lastDraftLenText = (typeof newest.draft_len === "number"
                    && newest.draft_len > 0)
                ? newest.draft_len.toFixed(1) + "\u00d7" : ""
        } else {
            poller.lastTtftText = ""
            poller.lastHitRateText = ""
            poller.lastOutputText = ""
            poller.lastDraftAccText = ""
            poller.lastDraftLenText = ""
        }

        // All-time bests and history size.
        var best = data.best || {}
        var bestPrefill = best.prefill && best.prefill.tok_s
        var bestDecode = best.decode && best.decode.tok_s
        poller.bestPrefillText = (typeof bestPrefill === "number")
            ? poller.formatRate(bestPrefill) : ""
        poller.bestDecodeText = (typeof bestDecode === "number")
            ? poller.formatRate(bestDecode) : ""
        poller.requestCount = requests.length

        // Slot occupancy.
        var slots = live.slots || {}
        poller.activeSlots = (typeof slots.active === "number") ? slots.active : 0
        poller.totalSlots = (typeof slots.total === "number") ? slots.total : 0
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
