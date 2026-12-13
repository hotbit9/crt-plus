// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef MACAPPS_H
#define MACAPPS_H

#include <QString>
#include <QStringList>

/// The path of the app installed with one of the bundle identifiers `ids`,
/// the first that has one, the copy the system itself opens when there are
/// more; one in the Trash is none, and so is one without `inside`, a path in
/// it, when given. "" when none is installed. Safe on any thread.
QString installedApp(const QStringList &ids, const QString &inside = QString());

#endif // MACAPPS_H
