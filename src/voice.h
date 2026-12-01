#pragma once

#include <QObject>
#include <QProcess>
#include <QTimer>

// Talking instead of typing, through Superwhisper. Superwhisper types what
// was said into the focused text box itself, so War Room only focuses the
// message box, starts or stops a recording, and shows whether it is
// listening.
class Voice : public QObject {
    Q_OBJECT
    // Superwhisper is installed and its service answered.
    Q_PROPERTY(bool available READ available NOTIFY changed)
    // "idle" | "recording" | "processing" (anything else Superwhisper
    // reports while busy is shown as "processing").
    Q_PROPERTY(QString phase READ phase NOTIFY changed)
    Q_PROPERTY(bool listening READ listening NOTIFY changed)
    Q_PROPERTY(QString error READ error NOTIFY changed)

public:
    // `superwhisper` overrides the executable (tests pass a fake script).
    explicit Voice(QObject *parent = nullptr, const QString &superwhisper = {});

    bool available() const { return m_available; }
    QString phase() const { return m_phase; }
    bool listening() const { return m_phase == QLatin1String("recording"); }
    QString error() const { return m_error; }

    // Maps Superwhisper's status JSON to a phase; public for tests.
    static QString phaseFromStatus(const QByteArray &json);

    // Starts listening, or stops and lets Superwhisper type the words.
    Q_INVOKABLE void toggle();
    // Throws the recording away.
    Q_INVOKABLE void cancel();

signals:
    void changed();

private:
    void poll();
    void run(const QStringList &args);

    QString m_program;
    bool m_available = false;
    QString m_phase = QStringLiteral("idle");
    QString m_error;
    QProcess m_status;
    QTimer m_timer;
};
