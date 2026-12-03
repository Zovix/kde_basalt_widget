#include "basalttoggle.h"

#include <QDateTime>
#include <errno.h>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QProcess>
#include <QTimer>
#include <signal.h>
#include <unistd.h>

QString BasaltToggle::unitName()
{
    // BASALT_WIDGET_UNIT is a test seam: tests/toggle_test.sh points it at a
    // throwaway unit name and puts fake systemctl/systemd-run binaries first on
    // PATH, so the lifecycle can be exercised without ever naming the real
    // basalt-server.service (an unguarded run of this class talks to the live
    // user manager).
    static const QString name = [] {
        QString n = qEnvironmentVariable("BASALT_WIDGET_UNIT").trimmed();
        n.remove(QLatin1Char(' '));
        if (n.isEmpty()) {
            return QStringLiteral("basalt-server.service");
        }
        if (!n.contains(QLatin1Char('.'))) {
            n += QStringLiteral(".service");
        }
        return n;
    }();
    return name;
}

QString BasaltToggle::unitState() const
{
    QProcess p;
    p.setProgram(QStringLiteral("systemctl"));
    p.setArguments({QStringLiteral("--user"), QStringLiteral("is-active"), unitName()});
    p.start();
    if (!p.waitForFinished(3000)) {
        p.kill();
        p.waitForFinished(1000);
        return {};
    }
    // `is-active` prints the state on stdout (active / inactive / activating /
    // deactivating / failed) and exits non-zero for anything but "active": the
    // exit code carries no information, the stdout does — including "failed",
    // which is how a crashed / non-zero-exiting server is detected.
    return QString::fromLocal8Bit(p.readAllStandardOutput()).trimmed();
}

void BasaltToggle::execAsync(const QString &executable, const QStringList &args,
                             std::function<void(bool, const QString &)> onDone)
{
    auto *proc = new QProcess(this);
    connect(proc, &QProcess::finished, proc,
            [proc, onDone](int exitCode, QProcess::ExitStatus) {
                const QString err = QString::fromLocal8Bit(proc->readAllStandardError()).trimmed();
                const bool ok = (exitCode == 0);
                proc->deleteLater();
                if (onDone) {
                    onDone(ok, err);
                }
            });
    // Watchdog: if the manager hangs, fail fast instead of wedgeing the widget.
    QTimer::singleShot(20000, proc, [proc]() { proc->kill(); });
    proc->start(executable, args);
}

BasaltToggle::BasaltToggle(QObject *parent) : QObject(parent)
{
    m_action = QStringLiteral("idle");

    m_livenessTimer.setInterval(2000);
    connect(&m_livenessTimer, &QTimer::timeout, this, &BasaltToggle::onLivenessCheck);

    m_stopTimer.setInterval(250);
    connect(&m_stopTimer, &QTimer::timeout, this, &BasaltToggle::onStopPoll);

    // Re-detect a server we started in a previous widget/Plasma session. The
    // unit is the source of truth for unit-managed servers; the pidfile is
    // kept only as a legacy fallback for servers started by an older version
    // of the widget (before systemd-run was introduced).
    m_lastUnitState = unitState();
    if (m_lastUnitState == QLatin1String("active")) {
        m_managedByUnit = true;
        setRunning(true);
        setManaged(true);
        setAction(QStringLiteral("already running (%1)").arg(unitName()));
    } else {
        int pid = -1;
        if (readPid(pid) && pidAlive(pid)) {
            m_pid = pid;
            m_managedByUnit = false;
            setRunning(true);
            setManaged(true);
            setAction(QStringLiteral("already running (pid %1)").arg(pid));
        }
    }

    m_livenessTimer.start();
}

QString BasaltToggle::pidFilePath()
{
    return QDir::homePath() + QStringLiteral("/.cache/plasma-basalt-widget/pid");
}

bool BasaltToggle::readPid(int &pid) const
{
    QFile f(pidFilePath());
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return false;
    }
    bool ok = false;
    pid = QString::fromUtf8(f.readAll()).trimmed().toInt(&ok);
    return ok && pid > 0;
}

void BasaltToggle::removePidFile() const
{
    QFile::remove(pidFilePath());
}

bool BasaltToggle::pidAlive(int pid)
{
    if (pid <= 0) {
        return false;
    }
    if (::kill(pid, 0) == 0) {
        return true;
    }
    return errno == EPERM;
}

void BasaltToggle::setRunning(bool running)
{
    if (m_running == running) {
        return;
    }
    m_running = running;
    emit runningChanged();
}

void BasaltToggle::setManaged(bool managed)
{
    if (m_managed == managed) {
        return;
    }
    m_managed = managed;
    emit managedChanged();
}

void BasaltToggle::setAction(const QString &action)
{
    if (m_action == action) {
        return;
    }
    m_action = action;
    emit actionChanged();
}

void BasaltToggle::start(const QString &scriptPath)
{
    if (m_startInFlight) {
        return;
    }

    const QString state = unitState();
    m_lastUnitState = state;

    if (state == QLatin1String("active")) {
        m_managedByUnit = true;
        removePidFile();
        setRunning(true);
        setManaged(true);
        setAction(QStringLiteral("already running (%1)").arg(unitName()));
        return;
    }

    // Legacy widget-started server (pre-systemd-run): keep it managed and leave
    // nothing to do.
    int pid = -1;
    if (readPid(pid) && pidAlive(pid)) {
        m_pid = pid;
        m_managedByUnit = false;
        setRunning(true);
        setManaged(true);
        setAction(QStringLiteral("already running (pid %1)").arg(pid));
        return;
    }

    // Say what is actually wrong: the previous `!isExecutable() && !exists()`
    // test only ever fired for a missing file, so a present-but-not-executable
    // script (or a directory) reached systemd-run and failed with a raw bus
    // message. Each guard below returns before any process is spawned.
    if (scriptPath.trimmed().isEmpty()) {
        setAction(QStringLiteral("error: no run script configured"));
        return;
    }
    // A relative path would be resolved against plasmashell's own working
    // directory, and --working-directory would point somewhere meaningless.
    if (!scriptPath.startsWith(QLatin1Char('/'))) {
        setAction(QStringLiteral("error: run script path must be absolute: %1").arg(scriptPath));
        return;
    }
    const QFileInfo scriptInfo(scriptPath);
    if (!scriptInfo.exists()) {
        setAction(QStringLiteral("error: run script not found: %1").arg(scriptPath));
        return;
    }
    if (!scriptInfo.isFile()) {
        setAction(QStringLiteral("error: run script is not a file: %1").arg(scriptPath));
        return;
    }
    if (!scriptInfo.isExecutable()) {
        setAction(QStringLiteral("error: run script is not executable: %1").arg(scriptPath));
        return;
    }
    const QFileInfo installDir(scriptInfo.absolutePath());
    if (!installDir.isDir()) {
        setAction(QStringLiteral("error: install path is not a directory: %1")
                      .arg(installDir.absoluteFilePath()));
        return;
    }

    const QString scriptDir = installDir.absoluteFilePath();
    m_startInFlight = true;
    setAction(QStringLiteral("starting (%1)...").arg(unitName()));

    const QStringList args = {
        // The user manager, NOT the system one: a missing --user silently
        // falls back to system mode (root prompt, root-owned unit).
        QStringLiteral("--user"),
        QStringLiteral("--unit=") + unitName(),
        QStringLiteral("--description=Basalt LLM server"),
        // Type=exec: systemd-run returns success only if the command line
        // actually started (default simple reports success at fork time).
        QStringLiteral("--property=Type=exec"),
        // Match the pre-unit 10 s grace period, then automatic SIGKILL.
        QStringLiteral("--property=TimeoutStopSec=10s"),
        // Script path may contain literal characters; do not expand.
        QStringLiteral("--expand-environment=no"),
        QStringLiteral("--working-directory=") + scriptDir,
        scriptPath,
    };
    // A transient unit left in `failed` state (crash, OOM kill, or a run script
    // that exited non-zero — e.g. the port was already taken) makes systemd-run
    // refuse the same unit name forever with "Unit ... was already loaded or has
    // a fragment file", which wedges Start. reset-failed unloads the stale unit;
    // for an inactive or absent unit it is a no-op, so its outcome is
    // deliberately ignored and systemd-run runs either way. (--replace is not a
    // systemd-run option; it belongs to systemctl.)
    execAsync(QStringLiteral("systemctl"),
              {QStringLiteral("--user"), QStringLiteral("reset-failed"), unitName()},
              [this, args](bool, const QString &) {
                  execAsync(QStringLiteral("systemd-run"), args,
                            [this](bool ok, const QString &err) {
                                m_startInFlight = false;
                                if (ok) {
                                    m_managedByUnit = true;
                                    m_pid = -1;
                                    m_lastUnitState = QStringLiteral("active");
                                    removePidFile();
                                    setRunning(true);
                                    setManaged(true);
                                    setAction(QStringLiteral("started (%1)").arg(unitName()));
                                } else {
                                    m_lastUnitState = unitState();
                                    setRunning(false);
                                    setManaged(false);
                                    setAction(QStringLiteral("error: failed to start server")
                                        + (err.isEmpty() ? QString()
                                                         : QStringLiteral(": ") + err));
                                }
                            });
              });
}

void BasaltToggle::stop()
{
    if (m_stopInFlight) {
        return;
    }

    const QString state = unitState();
    m_lastUnitState = state;

    if (state == QLatin1String("active")) {
        // Unit-managed: systemd handles SIGTERM -> TimeoutStopSec -> SIGKILL.
        m_stopInFlight = true;
        setAction(QStringLiteral("stopping (%1)...").arg(unitName()));
        execAsync(QStringLiteral("systemctl"),
                  {QStringLiteral("--user"), QStringLiteral("stop"), unitName()},
                  [this](bool ok, const QString &) {
                      m_stopInFlight = false;
                      m_managedByUnit = false;
                      m_pid = -1;
                      // We asked for this: inactive is the expected outcome (on
                      // failure keep the pre-stop state recorded above).
                      if (ok) {
                          m_lastUnitState = QStringLiteral("inactive");
                      }
                      removePidFile();
                      setRunning(false);
                      setManaged(false);
                      setAction(ok
                          ? QStringLiteral("stopped (%1)").arg(unitName())
                          : QStringLiteral("stop failed (%1)").arg(unitName()));
                  });
        return;
    }

    if (m_managedByUnit) {
        // Unit died externally (crash/failed/stopped by someone else): nothing to
        // stop, but report which kind of exit it was.
        m_managedByUnit = false;
        m_pid = -1;
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(state == QLatin1String("failed")
            ? QStringLiteral("exited unexpectedly (%1 failed)").arg(unitName())
            : QStringLiteral("stopped (%1)").arg(unitName()));
        return;
    }

    // Legacy pidfile path (pre-systemd-run server).
    int pid = m_pid;
    if (pid <= 0) {
        readPid(pid);
    }
    if (pid <= 0 || !pidAlive(pid)) {
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(QStringLiteral("not running"));
        return;
    }

    m_pid = pid;
    m_stopInFlight = true;
    m_stopDeadlineMs = QDateTime::currentMSecsSinceEpoch() + 10000; // 10 s grace, then SIGKILL
    m_stopTimer.start();
    ::kill(pid, SIGTERM);
    setAction(QStringLiteral("stopping (pid %1)...").arg(pid));
}

void BasaltToggle::onLivenessCheck()
{
    if (m_stopInFlight || m_startInFlight) {
        return;
    }

    const QString state = unitState();
    // Any change of the observed unit state rewrites `action` with the canonical
    // text for the new state. Without this, a stale "error: ..." from a failed
    // start could be displayed forever — including while the server is actually
    // running. While the state is unchanged the current message (an error, or
    // the last transition) is kept.
    const bool stateChanged = (state != m_lastUnitState);
    m_lastUnitState = state;

    if (state == QLatin1String("active")) {
        m_managedByUnit = true;
        m_pid = -1;
        removePidFile();
        if (!m_running || !m_managed) {
            setRunning(true);
            setManaged(true);
        }
        if (stateChanged || m_action.isEmpty() || m_action == QLatin1String("idle")) {
            setAction(QStringLiteral("running (%1)").arg(unitName()));
        }
        return;
    }

    if (m_managedByUnit) {
        // The unit went away on its own: external stop/restart leaves it
        // inactive, a crash or a non-zero exit leaves it `failed` — worth saying,
        // because a failed unit also means Start had to reset-failed it first.
        const bool crashed = (state == QLatin1String("failed"));
        m_managedByUnit = false;
        m_pid = -1;
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(crashed
            ? QStringLiteral("exited unexpectedly (%1 failed)").arg(unitName())
            : QStringLiteral("stopped (%1)").arg(unitName()));
        return;
    }

    // Legacy pidfile path.
    int pid = m_pid;
    if (pid <= 0) {
        readPid(pid);
    }
    if (pid > 0 && pidAlive(pid)) {
        m_pid = pid;
        if (!m_running || !m_managed) {
            setRunning(true);
            setManaged(true);
        }
        return;
    }
    if (m_running || m_managed || QFile::exists(pidFilePath())) {
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(QStringLiteral("stopped"));
    }
}

void BasaltToggle::onStopPoll()
{
    if (!pidAlive(m_pid)) {
        m_stopTimer.stop();
        m_stopInFlight = false;
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(QStringLiteral("stopped"));
        return;
    }
    if (QDateTime::currentMSecsSinceEpoch() >= m_stopDeadlineMs) {
        m_stopTimer.stop();
        m_stopInFlight = false;
        ::kill(m_pid, SIGKILL);
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(QStringLiteral("stopped (force-killed pid %1)").arg(m_pid));
    }
}
