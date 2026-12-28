// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef NATIVEALERT_H
#define NATIVEALERT_H

#include <QObject>
#include <QString>
#include <QVariantMap>

class NativeAlert : public QObject {
    Q_OBJECT
public:
    explicit NativeAlert(QObject *parent = nullptr) : QObject(parent) {}

    Q_INVOKABLE void message(const QString &title, const QString &text);
    Q_INVOKABLE bool confirm(const QString &title, const QString &text,
                              const QString &okLabel = QStringLiteral("OK"));
    /// A text field under `label`, with OK and Cancel: Return answers OK,
    /// Escape Cancel. Returns the text OK closed it with, "" for Cancel.
    /// With `needsText`, OK is disabled while the field holds nothing but
    /// spaces.
    Q_INVOKABLE QString prompt(const QString &title, const QString &label,
                                const QString &defaultValue = QString(),
                                bool needsText = false);

    /// A question the app asks on its own, with both answers named, in
    /// confirm()'s style. Returns 1 for the first button (the default, on
    /// Return), 0 for the second, and -1 for no answer: another modal window
    /// was up, so it was not shown, or closeAsk() closed it. Escape answers
    /// nothing, as AppKit gives it only to a button named Cancel.
    Q_INVOKABLE int ask(const QString &title, const QString &text,
                        const QString &firstLabel, const QString &secondLabel);

    /// The question ask() is showing no longer needs an answer: its alert
    /// closes, and ask() returns -1. Nothing happens when another modal window
    /// is in front of it.
    Q_INVOKABLE void closeAsk();

    /// Multi-line editor for a note. Returns the text the window closed with:
    /// closing COMMITS, there is no cancel, and the caller decides whether the
    /// text actually changed.
    ///
    /// Pasting a URL over a selection replaces the selection with a Markdown
    /// link, which is the one piece of rich text notes support.
    /// `sizeKey` names the remembered window size and position. The caller
    /// passes the note kind, so tab notes and window notes each keep one size
    /// and one position.
    /// `title` names what the note belongs to (the tab, panel or window) and
    /// `kind` says which sort of note it is ("Tab Note"), shown beneath it.
    /// `label` is the hint shown at the bottom, beside Close.
    ///
    /// `ai` describes the AI session last seen in what the note belongs to,
    /// and adds a section for it beneath the title. Keys, all strings:
    ///   "tool"          display name, e.g. "Claude Code"
    ///   "heading"       the section's first line; the tool's name when empty
    ///   "sessionId"     the section is shown only when this is not empty
    ///   "folder"        the session's folder; its row is shown only when set
    ///   "resumeCommand" e.g. "claude --resume <id>"; the Resume Session menu
    ///                   is shown only when set
    /// Clicking the session row copies resumeCommand (the session ID when
    /// there is none); clicking the folder row copies the full folder path.
    /// Choosing a resume item closes the window the way Close does, so the
    /// returned text is committed exactly as on Close; lastNoteAction() then
    /// names the choice.
    Q_INVOKABLE QString promptNote(const QString &title, const QString &label,
                                    const QString &defaultValue = QString(),
                                    const QString &sizeKey = QString(),
                                    const QString &kind = QString(),
                                    const QVariantMap &ai = QVariantMap());

    /// How the window of the last promptNote() call was closed: "" for Close,
    /// Escape and the title bar's close button; "here", "tab", "paneRight" or
    /// "paneDown" for the Resume Session choice; "setUpAITools" for the Set Up
    /// AI Tools button of its help, which closes it the way Close does. Read
    /// it right after promptNote() returns, once the returned text has been
    /// saved.
    Q_INVOKABLE QString lastNoteAction() const { return _lastNoteAction; }

private:
    QString _lastNoteAction;
    void *_askAlert = nullptr;  // the NSAlert ask() is showing
};

#endif // NATIVEALERT_H
