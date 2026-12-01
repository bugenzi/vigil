#include "voice.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>

Voice::Voice(QObject *parent, const QString &superwhisper)
    : QObject(parent),
      m_program(superwhisper.isEmpty() ? QStandardPaths::findExecutable("superwhisper") : superwhisper) {
    connect(&m_status, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        const bool ok = code == 0 && status == QProcess::NormalExit;
        const QString phase = ok ? phaseFromStatus(m_status.readAllStandardOutput()) : QStringLiteral("idle");
        // Listen often while a recording runs, so the button follows the
        // voice closely, and rarely otherwise, so an idle app costs nothing.
        m_timer.setInterval(phase == QLatin1String("idle") ? 3000 : 400);
        if (ok != m_available || phase != m_phase) {
            m_available = ok;
            m_phase = phase;
            emit changed();
        }
    });
    connect(&m_status, &QProcess::errorOccurred, this, [this](QProcess::ProcessError) {
        if (m_available) {
            m_available = false;
            emit changed();
        }
    });
    connect(&m_timer, &QTimer::timeout, this, &Voice::poll);
    if (!m_program.isEmpty()) {
        m_timer.start(3000);
        poll();
    }
}

QString Voice::phaseFromStatus(const QByteArray &json) {
    const QJsonObject status = QJsonDocument::fromJson(json).object();
    const QString phase = status.value("phase").toString();
    if (phase.isEmpty() || phase == QLatin1String("idle"))
        return QStringLiteral("idle");
    if (phase == QLatin1String("recording"))
        return phase;
    return QStringLiteral("processing");
}

void Voice::poll() {
    if (m_program.isEmpty() || m_status.state() != QProcess::NotRunning)
        return;
    m_status.start(m_program, {"status"});
}

void Voice::run(const QStringList &args) {
    if (m_program.isEmpty()) {
        m_error = tr("Superwhisper is not installed, so talking is not available.");
        emit changed();
        return;
    }
    m_error.clear();
    // The command returns at once; the service does the work, and the next
    // poll shows the new phase.
    QProcess::startDetached(m_program, args);
    m_timer.setInterval(300);
    QTimer::singleShot(150, this, &Voice::poll);
}

void Voice::toggle() { run({"record"}); }

void Voice::cancel() { run({"cancel"}); }
