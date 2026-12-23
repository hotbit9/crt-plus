// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "drophelper.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>

#import <AppKit/AppKit.h>

namespace {

// A new folder of its own under `kind` in the temporary folder, so that two
// drops of files with the same name never meet; the person's alone, as what is
// dropped or pasted may be a screenshot. nil when it cannot be made.
NSURL *newDropFolder(NSString *kind)
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:kind];
    path = [path stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSURL *url = [NSURL fileURLWithPath:path isDirectory:YES];
    if (![NSFileManager.defaultManager createDirectoryAtURL:url
                               withIntermediateDirectories:YES
                                                attributes:@{NSFilePosixPermissions: @0700}
                                                     error:nil])
        return nil;
    return url;
}

// `data` written to a new file at `file`, which only the person reads.
bool writePrivately(NSData *data, NSURL *file)
{
    return [NSFileManager.defaultManager createFileAtPath:file.path
                                                 contents:data
                                               attributes:@{NSFilePosixPermissions: @0600}];
}

// A picture on the pasteboard as PNG data: as it is when it is PNG already,
// converted from whatever else NSImage reads. nil when there is none.
NSData *pngFromPasteboard(NSPasteboard *pb)
{
    if (NSData *png = [pb dataForType:NSPasteboardTypePNG])
        return png;
    if (![pb canReadObjectForClasses:@[NSImage.class] options:nil])
        return nil;
    NSImage *image = [[[NSImage alloc] initWithPasteboard:pb] autorelease];
    NSData *tiff = image.TIFFRepresentation;
    if (!tiff)
        return nil;
    NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData:tiff];
    return [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

// Hands request `id`'s paths back on the main thread, after the caller has
// its id. The application is the context rather than the helper, as a file
// promise calls this from its own queue, where the helper may already be gone.
void postFilesReady(QPointer<DropHelper> helper, int id, const QStringList &paths)
{
    QMetaObject::invokeMethod(QCoreApplication::instance(), [helper, id, paths]() {
        if (helper)
            emit helper->filesReady(id, paths);
    }, Qt::QueuedConnection);
}

} // namespace

int DropHelper::receiveDroppedFiles()
{
    @autoreleasepool {
        NSPasteboard *pb = [NSPasteboard pasteboardWithName:NSPasteboardNameDrag];

        NSArray *receivers = [pb readObjectsForClasses:@[NSFilePromiseReceiver.class] options:nil];
        if (receivers.count > 0) {
            NSURL *folder = newDropFolder(@"Dropped Files");
            if (!folder)
                return 0;
            // How many times the reader below is called: once a promised
            // file, a receiver listing one type a file, and at least one.
            NSUInteger expected = 0;
            for (NSFilePromiseReceiver *receiver in receivers)
                expected += MAX(receiver.fileTypes.count, (NSUInteger)1);

            const int id = m_nextId++;
            QPointer<DropHelper> guard = this;
            // Written off the main thread, as the app that promised them may
            // take its time; the paths go back on the main thread, once every
            // promised file has come in or failed.
            // One queue, kept for the app's life: one file at a time, so the
            // count and the list below are only ever touched from it.
            static NSOperationQueue *queue = [] {
                NSOperationQueue *q = [[NSOperationQueue alloc] init];
                q.maxConcurrentOperationCount = 1;
                return q;
            }();
            __block NSUInteger remaining = expected;
            NSMutableArray<NSString *> *written = [NSMutableArray array];
            for (NSFilePromiseReceiver *receiver in receivers) {
                [receiver receivePromisedFilesAtDestination:folder
                                                    options:@{}
                                             operationQueue:queue
                                                     reader:^(NSURL *fileURL, NSError *error) {
                    if (!error && fileURL.path)
                        [written addObject:fileURL.path];
                    if (remaining == 0 || --remaining > 0)
                        return;
                    QStringList paths;
                    for (NSString *p in written)
                        paths << QString::fromNSString(p);
                    postFilesReady(guard, id, paths);
                }];
            }
            return id;
        }

        NSData *png = pngFromPasteboard(pb);
        if (!png)
            return 0;
        NSURL *folder = newDropFolder(@"Dropped Files");
        if (!folder)
            return 0;
        NSURL *file = [folder URLByAppendingPathComponent:@"Dropped Image.png"];
        const int id = m_nextId++;
        QStringList paths;
        if (writePrivately(png, file))
            paths << QString::fromNSString(file.path);
        postFilesReady(this, id, paths);
        return id;
    }
}

QString DropHelper::writePastedPicture()
{
    @autoreleasepool {
        NSPasteboard *pb = NSPasteboard.generalPasteboard;
        // Text first: a spreadsheet's cells, or a Finder file (its name), are
        // copied with a picture of them too, and are wanted as text.
        if ([pb stringForType:NSPasteboardTypeString].length > 0)
            return {};
        NSData *png = pngFromPasteboard(pb);
        if (!png)
            return {};
        NSURL *folder = newDropFolder(@"Pasted Images");
        if (!folder)
            return {};
        NSURL *file = [folder URLByAppendingPathComponent:@"Pasted Image.png"];
        return writePrivately(png, file) ? QString::fromNSString(file.path) : QString();
    }
}

bool DropHelper::isPicture(const QString &path) const
{
    static const QStringList kinds{QStringLiteral("png"), QStringLiteral("jpg"), QStringLiteral("jpeg"),
                                   QStringLiteral("gif"), QStringLiteral("webp")};
    const QFileInfo file(path);
    return file.isAbsolute() && file.isFile() && kinds.contains(file.suffix().toLower());
}
