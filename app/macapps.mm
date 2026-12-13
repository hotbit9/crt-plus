// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "macapps.h"

#include <QFileInfo>

#include <AppKit/AppKit.h>

QString installedApp(const QStringList &ids, const QString &inside)
{
    @autoreleasepool {
        for (const QString &id : ids) {
            // LaunchServices' order: the first is the one it opens.
            for (NSURL *url in [NSWorkspace.sharedWorkspace URLsForApplicationsWithBundleIdentifier:id.toNSString()]) {
                const QString path = QString::fromNSString(url.path);
                if (!path.contains(QLatin1String("/.Trash")) && QFileInfo::exists(path + QLatin1Char('/') + inside))
                    return path;
            }
        }
    }
    return {};
}
