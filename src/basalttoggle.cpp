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
    return QStringLiteral("basalt-server.service");
}

bool BasaltToggle::unitActive() const
{
    QProcess p;
    p.setProgram(QStringLiteral("systemctl"));
    p.setArguments({QStringLiteral("--user"), QStringLiteral("is-active"), unitName()});
    p.start();
    if (!p.waitForFinished(3000)) {
        p.kill();
        p.waitForFinished(1000);
        return false;
    }
    return QString::fromLocal8Bit(p.readAllStandardOutput()).trimmed()
        == QStringLiteral("active");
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
    if (unitActive()) {
        m_managedByUnit = true;
        setRunning(true);
        setManaged(true);
        setAction(QStringLiteral("already running (basalt-server.service)"));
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

    if (unitActive()) {
        m_managedByUnit = true;
        removePidFile();
        setRunning(true);
        setManaged(true);
        setAction(QStringLiteral("already running (basalt-server.service)"));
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

    if (scriptPath.trimmed().isEmpty()) {
        setAction(QStringLiteral("error: no run script configured"));
        return;
    }
    const QFileInfo scriptInfo(scriptPath);
    if (!scriptInfo.isExecutable() && !QFileInfo::exists(scriptPath)) {
        setAction(QStringLiteral("error: run script not found: %1").arg(scriptPath));
        return;
    }

    const QString scriptDir = scriptInfo.absolutePath();
    m_startInFlight = true;
    setAction(QStringLiteral("starting (basalt-server.service)..."));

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
    execAsync(QStringLiteral("systemd-run"), args, [this](bool ok, const QString &err) {
        m_startInFlight = false;
        if (ok) {
            m_managedByUnit = true;
            m_pid = -1;
            removePidFile();
            setRunning(true);
            setManaged(true);
            setAction(QStringLiteral("started (basalt-server.service)"));
        } else {
            setRunning(false);
            setManaged(false);
            setAction(QStringLiteral("error: failed to start server")
                + (err.isEmpty() ? QString() : QStringLiteral(": ") + err));
        }
    });
}

void BasaltToggle::stop()
{
    if (m_stopInFlight) {
        return;
    }

    if (unitActive()) {
        // Unit-managed: systemd handles SIGTERM -> TimeoutStopSec -> SIGKILL.
        m_stopInFlight = true;
        setAction(QStringLiteral("stopping (basalt-server.service)..."));
        execAsync(QStringLiteral("systemctl"),
                  {QStringLiteral("--user"), QStringLiteral("stop"), unitName()},
                  [this](bool ok, const QString &) {
                      m_stopInFlight = false;
                      m_managedByUnit = false;
                      m_pid = -1;
                      removePidFile();
                      setRunning(false);
                      setManaged(false);
                      setAction(ok
                          ? QStringLiteral("stopped (basalt-server.service)")
                          : QStringLiteral("stop failed (basalt-server.service)"));
                  });
        return;
    }

    if (m_managedByUnit) {
        // Unit died externally (crash/failed/stopped by someone else).
        m_managedByUnit = false;
        m_pid = -1;
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(QStringLiteral("stopped (basalt-server.service)"));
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

    if (unitActive()) {
        m_managedByUnit = true;
        m_pid = -1;
        removePidFile();
        if (!m_running || !m_managed) {
            setRunning(true);
            setManaged(true);
        }
        if (m_action.isEmpty() || m_action == QLatin1String("idle")) {
            setAction(QStringLiteral("running (basalt-server.service)"));
        }
        return;
    }

    if (m_managedByUnit) {
        // Unit went inactive on its own (crash, external stop, restart).
        m_managedByUnit = false;
        m_pid = -1;
        removePidFile();
        setRunning(false);
        setManaged(false);
        setAction(QStringLiteral("stopped (basalt-server.service)"));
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
