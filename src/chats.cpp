#include "chats.h"

Chats::Chats(QObject *parent, const QString &claude)
    : QObject(parent), m_claude(claude.isEmpty() ? Chat::findClaude() : claude), m_settings(nullptr, m_claude) {
    connect(&m_settings, &Chat::settingsChanged, this, [this] {
        for (Chat *chat : std::as_const(m_chats))
            applySettings(chat);
        emit settingsChanged();
    });
}

void Chats::setCurrent(const QString &sessionId) {
    if (sessionId == m_current)
        return;
    m_current = sessionId;
    // Leaving a new chat lets it finish starting in the background.
    m_draft.clear();
    emit currentChanged();
    emit currentStateChanged();
}

Chat *Chats::open() const {
    return m_chats.value(m_current.isEmpty() ? m_draft : m_current);
}

bool Chats::running() const { return open() && open()->running(); }
QString Chats::status() const { return open() ? open()->status() : QString(); }
QString Chats::error() const { return open() ? open()->error() : QString(); }
qint64 Chats::startedAt() const { return open() ? open()->startedAt() : 0; }
QStringList Chats::queued() const { return open() ? open()->queued() : QStringList(); }

QStringList Chats::runningIds() const {
    QStringList ids;
    for (auto it = m_chats.cbegin(); it != m_chats.cend(); ++it)
        if (it.value()->running() && !it.key().startsWith(QStringLiteral("new:")))
            ids << it.key();
    ids.sort();
    return ids;
}

void Chats::setLiveCheck(Chat::LiveCheck check) {
    m_liveCheck = std::move(check);
    for (Chat *chat : std::as_const(m_chats))
        chat->setLiveCheck(m_liveCheck);
}

void Chats::setPermissionMode(const QString &mode) { m_settings.setPermissionMode(mode); }
void Chats::setModel(const QString &model) { m_settings.setModel(model); }
void Chats::setEffort(const QString &effort) { m_settings.setEffort(effort); }
void Chats::setPlainWords(bool on) { m_settings.setPlainWords(on); }

void Chats::applySettings(Chat *chat) const {
    chat->setPermissionMode(m_settings.permissionMode());
    chat->setModel(m_settings.model());
    chat->setEffort(m_settings.effort());
    chat->setPlainWords(m_settings.plainWords());
}

Chat *Chats::create(const QString &key) {
    auto *chat = new Chat(this, m_claude);
    applySettings(chat);
    chat->setLiveCheck(m_liveCheck);
    m_chats.insert(key, chat);
    const auto isOpen = [this, chat] { return chat == open(); };
    const auto changed = [this, isOpen] {
        if (isOpen())
            emit currentStateChanged();
    };
    connect(chat, &Chat::statusChanged, this, changed);
    connect(chat, &Chat::errorChanged, this, changed);
    connect(chat, &Chat::queueChanged, this, changed);
    connect(chat, &Chat::runningChanged, this, changed);
    connect(chat, &Chat::runningChanged, this, &Chats::runningIdsChanged);
    connect(chat, &Chat::finished, this, [this, isOpen](bool ok) {
        if (isOpen())
            emit finished(ok);
    });
    connect(chat, &Chat::sendFailed, this, [this, chat, isOpen](const QString &text) {
        if (isOpen())
            emit sendFailed(text);
        else
            chat->putBack(text);
    });
    connect(chat, &Chat::sessionStarted, this, [this, chat](const QString &id) {
        const QString key = m_chats.key(chat);
        if (id == key || m_chats.contains(id))
            return;
        m_chats.remove(key);
        m_chats.insert(id, chat);
        emit runningIdsChanged();
        // Only the chat on screen moves the window; one left behind just
        // shows up in the list. Until the window opens it, this stays the
        // new chat on screen, so a message typed meanwhile still joins it.
        if (key == m_draft || key == m_current) {
            if (key == m_draft)
                m_draft = id;
            emit sessionStarted(id);
        }
    });
    return chat;
}

void Chats::send(const QString &sessionId, const QString &cwd, const QString &text) {
    if (text.trimmed().isEmpty())
        return;
    QString key = sessionId;
    if (key.isEmpty()) {
        if (m_draft.isEmpty())
            m_draft = QStringLiteral("new:%1").arg(++m_drafts);
        key = m_draft;
    }
    Chat *chat = m_chats.value(key);
    if (!chat)
        chat = create(key);
    chat->send(sessionId, cwd, text);
    emit currentStateChanged();
}

int Chats::startMany(const QString &cwd, const QStringList &prompts) {
    int started = 0;
    for (const QString &prompt : prompts) {
        if (prompt.trimmed().isEmpty() || started == 3)
            continue;
        // Its own key, never the window's new chat, so none of them pulls
        // the window along when it gets its id.
        const QString key = QStringLiteral("new:%1").arg(++m_drafts);
        create(key)->send(QString(), cwd, prompt.trimmed());
        ++started;
    }
    if (started)
        emit currentStateChanged();
    return started;
}

void Chats::newChat() {
    if (m_draft.isEmpty())
        return;
    m_draft.clear();
    emit currentStateChanged();
}

void Chats::stop() {
    if (Chat *chat = open())
        chat->stop();
}

void Chats::stopSession(const QString &sessionId) {
    if (Chat *chat = m_chats.value(sessionId))
        chat->stop();
}

void Chats::steer(const QString &sessionId, const QString &cwd, const QString &text) {
    Chat *chat = m_chats.value(sessionId);
    if (!chat) {
        send(sessionId, cwd, text);
        return;
    }
    chat->steer(sessionId, cwd, text);
    emit currentStateChanged();
}

void Chats::removeQueued(int index) {
    if (Chat *chat = open())
        chat->removeQueued(index);
}

void Chats::clearQueue() {
    if (Chat *chat = open())
        chat->clearQueue();
}

void Chats::sendQueued() {
    if (Chat *chat = open())
        chat->sendQueued();
}
