#pragma once

#include <QObject>
#include <QString>
#include <QTimer>
#include <QProcess>
#include <functional>
#include <QtQml/qqmlregistration.h>

class BasaltToggle : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool running READ running NOTIFY runningChanged)
    Q_PROPERTY(bool managed READ managed NOTIFY managedChanged)
    Q_PROPERTY(QString action READ action NOTIFY actionChanged)

public:
    explicit BasaltToggle(QObject *parent = nullptr);

    bool running() const { return m_running; }
    bool managed() const { return m_managed; }
    QString action() const { return m_action; }

    Q_INVOKABLE void start(const QString &scriptPath);
    Q_INVOKABLE void stop();

signals:
    void runningChanged();
    void managedChanged();
    void actionChanged();

private slots:
    void onLivenessCheck();
    void onStopPoll();

private:
    void setRunning(bool running);
    void setManaged(bool managed);
    void setAction(const QString &action);

    void execAsync(const QString &executable, const QStringList &args,
                   std::function<void(bool ok, const QString &err)> onDone);
    // Raw `systemctl --user is-active` output for our unit: "active", "inactive",
    // "activating", "deactivating" or "failed" (empty when the query failed).
    // "failed" is the state a crashed / non-zero-exiting server leaves behind,
    // and it is what makes a plain is-active()=="active" check lossy.
    QString unitState() const;
    static QString unitName();

    static QString pidFilePath();
    bool readPid(int &pid) const;
    void removePidFile() const;
    static bool pidAlive(int pid);

    QTimer m_livenessTimer;
    QTimer m_stopTimer;
    bool m_running = false;
    bool m_managed = false;
    QString m_action;
    int m_pid = -1;
    qint64 m_stopDeadlineMs = 0;

    QString m_lastUnitState;

    bool m_managedByUnit = false;
    bool m_startInFlight = false;
    bool m_stopInFlight = false;
};
