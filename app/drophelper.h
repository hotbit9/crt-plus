// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef DROPHELPER_H
#define DROPHELPER_H

#include <QObject>
#include <QStringList>

/// Files from a drag that brings no file path: a picture alone (an image
/// dragged out of a browser), or a promise to write the file once it is
/// dropped (the screenshot thumbnail, Photos, Mail); and a picture pasted.
/// Each is written to a new folder of its own in the temporary folder, only
/// the person's, and its path handed back, so a terminal can type it as it
/// types a dragged file's path.
class DropHelper : public QObject {
    Q_OBJECT
public:
    explicit DropHelper(QObject *parent = nullptr) : QObject(parent) {}

    /// Called from a drop, while macOS's drag pasteboard still holds what was
    /// dropped. Returns a request id when the drag held promised files or a
    /// picture: filesReady(id, paths) follows once they are written, at once
    /// for a picture and later for promised files. Returns 0 when there is
    /// nothing to write.
    Q_INVOKABLE int receiveDroppedFiles();

    /// A picture alone on the clipboard (a screenshot copied, an image copied
    /// out of a browser), written as a dropped one is; its path. "" when the
    /// clipboard holds text, which goes in as text, or no picture, or it could
    /// not be written.
    Q_INVOKABLE QString writePastedPicture();

    /// Whether `path` is a file of a picture an AI tool takes as one: PNG,
    /// JPEG, GIF or WebP, by its name.
    Q_INVOKABLE bool isPicture(const QString &path) const;

signals:
    /// The files of request `id`, written; `paths` is empty when none could be.
    void filesReady(int id, const QStringList &paths);

private:
    int m_nextId = 1;
};

#endif // DROPHELPER_H
