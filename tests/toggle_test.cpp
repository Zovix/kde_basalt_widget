// tests/toggle_test.cpp — drives the real BasaltToggle lifecycle against fake
// systemctl / systemd-run binaries (installed first on PATH by
// tests/toggle_test.sh) and a throwaway unit name (BASALT_WIDGET_UNIT).
//
// It never talks to the real systemd user manager and never touches
// basalt-server.service — the final check asserts the real unit name does not
// even appear in the call log.
//
// Covered:
//   F1  a unit left in `failed` state must not wedge Start (reset-failed first)
//   F2  run-script validation messages
//   F3  `action` is rewritten when the observed unit state changes
//
// Environment provided by tests/toggle_test.sh:
//   BASALT_WIDGET_UNIT, HOME, PATH, BASALT_TEST_STATE, BASALT_TEST_LOG,
//   BASALT_TEST_SCRIPT, BASALT_TEST_NONEXEC, BASALT_TEST_MISSING

#include "basalttoggle.h"

#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QString>
#include <QStringList>
#include <QTimer>
#include <functional>

static int g_checks = 0;
static int g_failures = 0;

// Fixtures (file scope: the test is a chain of nested one-shot timers).
static BasaltToggle *g_toggle = nullptr;
static QString g_unit, g_script, g_nonexec, g_missing;

static void check(const QString &label, bool ok, const QString &actual = QString())
{
    ++g_checks;
    if (ok) {
        printf("PASS  %s\n", qPrintable(label));
    } else {
        ++g_failures;
        printf("FAIL  %s   got: %s\n", qPrintable(label), qPrintable(actual));
    }
    fflush(stdout);
}

static QString readFile(const QString &path, bool *okOut = nullptr)
{
    QFile f(path);
    const bool ok = f.open(QIODevice::ReadOnly | QIODevice::Text);
    if (okOut) {
        *okOut = ok;
    }
    return ok ? QString::fromUtf8(f.readAll()).trimmed() : QString();
}

static void writeFile(const QString &path, const QString &content)
{
    QFile f(path);
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
        f.write(content.toUtf8());
    }
}

static QString stateFilePath() { return qEnvironmentVariable("BASALT_TEST_STATE"); }
static QString logFilePath() { return qEnvironmentVariable("BASALT_TEST_LOG"); }

// Simulate what systemd does to the unit: active / inactive / failed.
static void setUnitState(const QString &state) { writeFile(stateFilePath(), state + "\n"); }
static QString fakeUnitState() { return readFile(stateFilePath()); }

static QStringList callLog()
{
    bool ok = false;
    const QString raw = readFile(logFilePath(), &ok);
    return ok ? raw.split('\n', Qt::SkipEmptyParts) : QStringList{};
}

static void clearCallLog() { writeFile(logFilePath(), ""); }

// Index of the first log line mentioning `needle`, or -1.
static int indexOfCall(const QString &needle)
{
    const QStringList lines = callLog();
    for (int i = 0; i < lines.size(); ++i) {
        if (lines.at(i).contains(needle)) {
            return i;
        }
    }
    return -1;
}

static int countCalls(const QString &needle)
{
    int n = 0;
    const QStringList lines = callLog();
    for (const QString &l : lines) {
        if (l.contains(needle)) {
            ++n;
        }
    }
    return n;
}

// reset-failed must be issued before systemd-run, and both must be there.
static bool resetFailedBeforeSystemdRun()
{
    const int reset = indexOfCall(QStringLiteral("reset-failed"));
    const int run = indexOfCall(QStringLiteral("systemd-run"));
    return reset >= 0 && run >= 0 && reset < run;
}

static void after(int ms, std::function<void()> fn)
{
    QTimer::singleShot(ms, [fn = std::move(fn)] { fn(); });
}

static void finish()
{
    if (g_failures == 0) {
        printf("ALL PASS (%d checks)\n", g_checks);
    } else {
        printf("%d FAILURES of %d\n", g_failures, g_checks);
    }
    fflush(stdout);
    qApp->exit(g_failures == 0 ? 0 : 1);
}

// ---- phases, chained through the 2 s liveness timer ----

static void phaseStop();
static void phaseStaleError();
static void phaseIsolation();

static void phaseCrashAndRecover()
{
    BasaltToggle &t = *g_toggle;
    check("start() reports started", t.action().startsWith(QStringLiteral("started (")), t.action());
    check("start() sets running + managed", t.running() && t.managed(),
          QStringLiteral("running=%1 managed=%2").arg(t.running()).arg(t.managed()));
    check("fake unit state became active", fakeUnitState() == QLatin1String("active"),
          fakeUnitState());
    check("start clears a stale failed unit with reset-failed", resetFailedBeforeSystemdRun(),
          callLog().join(" | "));
    check("start calls systemd-run for this unit",
          indexOfCall(QStringLiteral("--unit=") + g_unit) >= 0, callLog().join(" | "));

    // The server dies (crash / OOM / non-zero exit): systemd leaves the
    // transient unit in `failed` state.
    setUnitState(QStringLiteral("failed"));
    after(2600, [] {
        check("a failed unit is reported as exited unexpectedly",
              g_toggle->action().startsWith(QStringLiteral("exited unexpectedly")),
              g_toggle->action());
        check("a failed unit clears running + managed",
              !g_toggle->running() && !g_toggle->managed(),
              QStringLiteral("running=%1 managed=%2")
                  .arg(g_toggle->running()).arg(g_toggle->managed()));

        // F1 regression: without reset-failed the fake systemd-run refuses the
        // still-loaded unit with systemd's own wording, so Start would end in
        // an error instead of `started`.
        clearCallLog();
        g_toggle->start(g_script);
        after(1500, [] {
            check("Start works again after the server died (F1)",
                  g_toggle->action().startsWith(QStringLiteral("started (")), g_toggle->action());
            check("recovery ran reset-failed before systemd-run", resetFailedBeforeSystemdRun(),
                  callLog().join(" | "));
            check("recovery did not need a systemd-run retry",
                  countCalls(QStringLiteral("systemd-run")) == 1,
                  QString::number(countCalls(QStringLiteral("systemd-run"))));
            check("unit state is active again", fakeUnitState() == QLatin1String("active"),
                  fakeUnitState());
            phaseStop();
        });
    });
}

static void phaseStop()
{
    clearCallLog();
    g_toggle->stop();
    after(1500, [] {
        check("stop() reports stopped", g_toggle->action().startsWith(QStringLiteral("stopped (")),
              g_toggle->action());
        check("stop() clears running + managed", !g_toggle->running() && !g_toggle->managed(),
              QStringLiteral("running=%1 managed=%2")
                  .arg(g_toggle->running()).arg(g_toggle->managed()));
        check("stop() uses systemctl --user stop for this unit",
              indexOfCall(QStringLiteral("stop ") + g_unit) >= 0, callLog().join(" | "));
        phaseStaleError();
    });
}

static void phaseStaleError()
{
    // A validation error is shown while nothing changes…
    g_toggle->start(QStringLiteral("Builds/basalt/run-x.sh"));
    check("a validation error is shown while nothing changes",
          g_toggle->action().startsWith(QStringLiteral("error:")), g_toggle->action());

    // …but a unit-state change replaces it (started elsewhere, say).
    setUnitState(QStringLiteral("active"));
    after(2600, [] {
        check("a unit-state change replaces the stale error (F3)",
              g_toggle->action().startsWith(QStringLiteral("running (")), g_toggle->action());
        check("an externally started unit is adopted",
              g_toggle->running() && g_toggle->managed(),
              QStringLiteral("running=%1 managed=%2")
                  .arg(g_toggle->running()).arg(g_toggle->managed()));

        g_toggle->start(g_script);
        check("start() on a running unit reports already running",
              g_toggle->action().startsWith(QStringLiteral("already running (")),
              g_toggle->action());
        phaseIsolation();
    });
}

static void phaseIsolation()
{
    const QStringList log = callLog();
    bool touchedRealUnit = false;
    for (const QString &l : log) {
        if (l.contains(QStringLiteral("basalt-server.service"))) {
            touchedRealUnit = true;
        }
    }
    check("the real basalt-server.service was never named", !touchedRealUnit, log.join(" | "));
    check("the sandbox unit name was used throughout",
          !log.isEmpty() && indexOfCall(g_unit) >= 0, log.join(" | "));
    finish();
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);

    g_unit = qEnvironmentVariable("BASALT_WIDGET_UNIT");
    g_script = qEnvironmentVariable("BASALT_TEST_SCRIPT");
    g_nonexec = qEnvironmentVariable("BASALT_TEST_NONEXEC");
    g_missing = qEnvironmentVariable("BASALT_TEST_MISSING");

    // The fakes start out with the unit inactive; HOME is sandboxed so the
    // legacy pidfile path is inside the sandbox too.
    setUnitState(QStringLiteral("inactive"));
    g_toggle = new BasaltToggle(&app);
    BasaltToggle &t = *g_toggle;

    check("constructs idle when the unit is inactive",
          t.action() == QLatin1String("idle") && !t.running() && !t.managed(),
          t.action() + " / running=" + (t.running() ? "1" : "0"));

    // The constructor queries the unit; start the log fresh so the "no
    // processes spawned" check below means what it says.
    clearCallLog();

    // ---- F2: validation messages, none of which may spawn a process ----
    t.start(QString());
    check("start(\"\") reports no run script configured",
          t.action() == QLatin1String("error: no run script configured"), t.action());

    t.start(QStringLiteral("Builds/basalt/run-x.sh"));
    check("start(relative) reports a path that must be absolute",
          t.action().startsWith(QLatin1String("error: run script path must be absolute")),
          t.action());

    t.start(g_missing);
    check("start(missing file) reports run script not found",
          t.action().startsWith(QLatin1String("error: run script not found:")), t.action());

    t.start(QFileInfo(g_nonexec).absolutePath());
    check("start(directory) reports run script is not a file",
          t.action().startsWith(QLatin1String("error: run script is not a file:")), t.action());

    t.start(g_nonexec);
    check("start(non-executable) reports run script is not executable",
          t.action().startsWith(QLatin1String("error: run script is not executable:")),
          t.action());

    // A rejected start must not touch the unit at all. (The log may hold the
    // liveness timer's periodic `is-active` queries — those are read-only.)
    check("validation spawned no state-changing processes",
          countCalls(QStringLiteral("systemd-run")) == 0
              && countCalls(QStringLiteral("reset-failed")) == 0
              && countCalls(QStringLiteral(" stop ")) == 0,
          callLog().join(" | "));

    // ---- F1 / F3 ----
    clearCallLog();
    t.start(g_script);
    after(1500, phaseCrashAndRecover);

    return app.exec();
}
