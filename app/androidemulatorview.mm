// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// Manual reference counting, as the rest of CRT Plus's .mm files.
//
// Threads. The GUI thread owns the item and its link to the emulator
// (AndroidEmulatorConnection), whose calls answer through the event loop.
// The render thread uploads the frame shown from the file the emulator
// writes it to, in updatePaintNode, the GUI thread blocked meanwhile.

#include "androidemulatorview.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFileInfo>
#include <QImage>
#include <QJSEngine>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QPointer>
#include <QQuickWindow>
#include <QSGGeometryNode>
#include <QSGRendererInterface>
#include <QSGTextureMaterial>
#include <QStandardPaths>
#include <QUuid>
#include <QtQuick/qsgtexture_platform.h>

#include <algorithm>
#include <cmath>
#include <utility>
#include <vector>

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <dispatch/dispatch.h>

namespace {

// ---- the picture ----------------------------------------------------------------

// The frame as a texture of the scene, drawn in a rectangle with rounded
// corners: a fan of triangles about its centre, the frame mapped across it.
//
// The emulator writes each frame to a file mapped into this process
// (AndroidFrameFile). Metal wraps the mapping as a buffer without copying
// it, and each new frame is blitted from it into a texture of the GPU's own
// in this frame's command buffer, before its passes. The emulator may write
// the next frame meanwhile: no lock is shared with it, so a frame may tear.
//
// Drawn at no more than half its size, the frame is drawn from a mipmap
// level of the texture, as SimulatorView's SurfaceNode draws a surface
// there, by the same rule and for the same reason: sampled linearly, the
// frame itself would skip some of its pixels and break up text and thin
// lines. The levels are made only then.
//
// Qt's Metal command buffers do not retain what they use, so the buffer and
// the textures are held by every frame that drew them until the GPU is done
// with it, and the buffer holds the file, so the mapping outlives them.
class FrameNode : public QSGGeometryNode
{
public:
    explicit FrameNode(QQuickWindow *window)
        : m_window(window),
          m_geometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 0)
    {
        m_geometry.setDrawingMode(QSGGeometry::DrawTriangles);
        setGeometry(&m_geometry);
        m_material.setFiltering(QSGTexture::Linear);
        setMaterial(&m_material);
        // Emitted on the render thread, which also destroys this node.
        m_afterRendering = QObject::connect(window, &QQuickWindow::afterRendering, window,
                                            [this] { keepForFrame(); }, Qt::DirectConnection);
    }

    ~FrameNode() override
    {
        QObject::disconnect(m_afterRendering);
        delete m_texture;
        [m_level release];
        [m_levels release];
        [m_buffer release];
    }

    // Render thread. Shows frame `serial` of `file`, `size` as seen, in
    // `rect` with corners of `radius`, at `scale` of its size in the
    // window's pixels; false if Metal cannot.
    bool setFrame(const std::shared_ptr<AndroidFrameFile> &file, QSize size, quint64 serial,
                  const QRectF &rect, qreal radius, qreal scale)
    {
        if (!file || size.isEmpty() || qsizetype(size.width()) * size.height() * 4 > file->length())
            return false;
        @autoreleasepool {
            QSGRendererInterface *renderer = m_window->rendererInterface();
            auto device = (id<MTLDevice>)renderer->getResource(m_window, QSGRendererInterface::DeviceResource);
            // This frame's: Qt begins it before it syncs the scene, so that an
            // updatePaintNode() can record into it (QSGDefaultRenderContext::
            // prepareSync()).
            auto commandBuffer = (id<MTLCommandBuffer>)renderer->getResource(
                m_window, QSGRendererInterface::CommandListResource);
            if (!device || !commandBuffer)
                return false;
            if (file != m_file) {
                [m_buffer release];
                // The page-aligned mapping, whole pages long (AndroidFrameFile),
                // as Metal needs it to wrap it. The buffer holds the file until
                // it is let go itself.
                std::shared_ptr<AndroidFrameFile> held = file;
                m_buffer = [device newBufferWithBytesNoCopy:const_cast<uchar *>(file->data())
                                                     length:NSUInteger(file->length())
                                                    options:MTLResourceStorageModeShared
                                                deallocator:^(void *, NSUInteger) { (void)held; }];
                m_file = m_buffer ? file : nullptr;
                m_uploaded = false;
                if (!m_buffer)
                    return false;
            }
            if (!m_levels || size != m_size) {
                // Rotated, the frame is another shape.
                [m_level release];
                m_level = nil;
                [m_levels release];
                MTLTextureDescriptor *descriptor =
                    [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                                       width:NSUInteger(size.width())
                                                                      height:NSUInteger(size.height())
                                                                   mipmapped:YES];
                descriptor.usage = MTLTextureUsageShaderRead;
                descriptor.storageMode = MTLStorageModePrivate;
                m_levels = [device newTextureWithDescriptor:descriptor];
                m_size = m_levels ? size : QSize();
                m_uploaded = false;
                m_drawn = nil;
                if (!m_levels)
                    return false;
            }
            const NSUInteger level = levelFor(scale);
            const bool upload = !m_uploaded || serial != m_serial;
            const bool mipmaps = level > 0 && (upload || !m_mipmapsMade);
            if (upload || mipmaps) {
                id<MTLBlitCommandEncoder> blit = [commandBuffer blitCommandEncoder];
                if (upload) {
                    // Its rows from the top, each width * 4 bytes, RGBA (measured).
                    const NSUInteger width = NSUInteger(size.width());
                    const NSUInteger height = NSUInteger(size.height());
                    [blit copyFromBuffer:m_buffer sourceOffset:0 sourceBytesPerRow:width * 4
                     sourceBytesPerImage:width * height * 4 sourceSize:MTLSizeMake(width, height, 1)
                               toTexture:m_levels destinationSlice:0 destinationLevel:0
                       destinationOrigin:MTLOriginMake(0, 0, 0)];
                    m_uploaded = true;
                    m_serial = serial;
                    m_mipmapsMade = false;
                }
                if (mipmaps) {
                    [blit generateMipmapsForTexture:m_levels];
                    m_mipmapsMade = true;
                }
                [blit endEncoding];
                // Held by the frame now: a node destroyed before the frame is
                // rendered is not there to hold them then.
                keepForFrame();
            }
            id<MTLTexture> drawn = m_levels;
            if (level > 0) {
                if (!m_level || level != m_levelShown) {
                    [m_level release];
                    m_level = [m_levels newTextureViewWithPixelFormat:MTLPixelFormatRGBA8Unorm
                                                          textureType:MTLTextureType2D
                                                               levels:NSMakeRange(level, 1)
                                                               slices:NSMakeRange(0, 1)];
                    m_levelShown = level;
                }
                if (m_level)
                    drawn = m_level;
            }
            if (drawn != m_drawn) {
                // Opaque: the emulator's frames are (measured).
                QSGTexture *texture = QNativeInterface::QSGMetalTexture::fromNative(
                    drawn, m_window, QSize(int(drawn.width), int(drawn.height)));
                m_material.setTexture(texture);
                delete m_texture;
                m_texture = texture;
                m_drawn = drawn;
                markDirty(QSGNode::DirtyMaterial);
            }
        }
        if (rect != m_rect || radius != m_radius) {
            setShape(rect, radius);
            markDirty(QSGNode::DirtyGeometry);
        }
        return true;
    }

private:
    // The level of the texture to draw at `scale`: the smallest one still
    // drawn at no more than its own size (SurfaceNode::textureFor()).
    NSUInteger levelFor(qreal scale) const
    {
        const NSUInteger longest = NSUInteger(std::max(m_size.width(), m_size.height()));
        NSUInteger level = 0;
        while ((longest >> (level + 1)) > 0 && scale * qreal(NSUInteger(1) << (level + 1)) <= 1)
            ++level;
        return level;
    }

    // The triangles: the centre and each pair of neighbouring points of the
    // outline, which goes round clockwise, each corner a quarter circle of
    // `radius` (none at 0).
    void setShape(const QRectF &rect, qreal radius)
    {
        m_rect = rect;
        m_radius = radius;
        const qreal r = std::clamp(radius, 0.0, std::min(rect.width(), rect.height()) / 2);
        const int steps = r > 0 ? 12 : 0;
        const QPointF centres[4] = {{rect.left() + r, rect.top() + r}, {rect.right() - r, rect.top() + r},
                                    {rect.right() - r, rect.bottom() - r}, {rect.left() + r, rect.bottom() - r}};
        std::vector<QPointF> outline;
        outline.reserve(size_t(4 * (steps + 1)));
        for (int corner = 0; corner < 4; ++corner) {
            // From the left of the top left corner, on round: y runs down.
            const qreal start = M_PI * (1 + 0.5 * corner);
            for (int step = 0; step <= steps; ++step) {
                const qreal angle = start + (steps > 0 ? M_PI / 2 * step / steps : 0);
                outline.push_back(centres[corner] + QPointF(std::cos(angle), std::sin(angle)) * r);
            }
        }
        const int count = int(outline.size());
        m_geometry.allocate(count * 3);
        QSGGeometry::TexturedPoint2D *vertices = m_geometry.vertexDataAsTexturedPoint2D();
        auto set = [&rect](QSGGeometry::TexturedPoint2D &vertex, QPointF point) {
            vertex.set(float(point.x()), float(point.y()), float((point.x() - rect.left()) / rect.width()),
                       float((point.y() - rect.top()) / rect.height()));
        };
        for (int i = 0; i < count; ++i) {
            set(vertices[3 * i], rect.center());
            set(vertices[3 * i + 1], outline[size_t(i)]);
            set(vertices[3 * i + 2], outline[size_t((i + 1) % count)]);
        }
    }

    // Render thread, once each frame of the window is recorded, before it is
    // committed: the frame holds the buffer and the textures until it is
    // done.
    void keepForFrame()
    {
        if (!m_levels)
            return;
        @autoreleasepool {
            auto commandBuffer = (id<MTLCommandBuffer>)m_window->rendererInterface()->getResource(
                m_window, QSGRendererInterface::CommandListResource);
            id<MTLBuffer> buffer = m_buffer;
            id<MTLTexture> levels = m_levels;
            id<MTLTexture> level = m_level;
            [commandBuffer addCompletedHandler:^(id<MTLCommandBuffer>) {
                (void)buffer;
                (void)levels;
                (void)level;
            }];
        }
    }

    QQuickWindow *m_window;
    QMetaObject::Connection m_afterRendering;
    QSGGeometry m_geometry;
    QSGOpaqueTextureMaterial m_material;
    QSGTexture *m_texture = nullptr;                 // what m_material draws: wraps m_drawn
    std::shared_ptr<AndroidFrameFile> m_file;        // the file m_buffer wraps
    id<MTLBuffer> m_buffer = nil;
    id<MTLTexture> m_levels = nil;                   // the frame, at m_size, with room for its mipmap levels
    QSize m_size;
    bool m_uploaded = false;                         // m_levels holds frame m_serial
    quint64 m_serial = 0;
    bool m_mipmapsMade = false;                      // its levels below the first are of that frame
    id<MTLTexture> m_level = nil;                    // a view of level m_levelShown, when it is not the first
    NSUInteger m_levelShown = 0;
    id<MTLTexture> m_drawn = nil;                    // m_levels or m_level; nil once let go
    QRectF m_rect;
    qreal m_radius = -1;
};

QPointF ratioIn(const QRectF &rect, const QPointF &position)
{
    return QPointF(std::clamp((position.x() - rect.left()) / rect.width(), 0.0, 1.0),
                   std::clamp((position.y() - rect.top()) / rect.height(), 0.0, 1.0));
}

// The point at ratio `seen` of the frame as it is seen as a ratio of the
// panel upright, which touches are given in. Measured on API 35, each by a
// touch on what the frame showed there: a quarter to the left (1) and to the
// right (3), and half round (2).
QPointF toPanel(AndroidEmulatorView::Orientation orientation, QPointF seen)
{
    switch (orientation) {
    case AndroidEmulatorView::LandscapeLeft:
        return QPointF(1 - seen.y(), seen.x());
    case AndroidEmulatorView::PortraitUpsideDown:
        return QPointF(1 - seen.x(), 1 - seen.y());
    case AndroidEmulatorView::LandscapeRight:
        return QPointF(seen.y(), 1 - seen.x());
    default:
        return seen;
    }
}

// The W3C name (KeyboardEvent.key) of a key that types no character, as
// the emulator takes it; "" for any other.
QString keyName(int key)
{
    switch (key) {
    case Qt::Key_Return:
    case Qt::Key_Enter:
        return QStringLiteral("Enter");
    case Qt::Key_Backspace:
        return QStringLiteral("Backspace");
    case Qt::Key_Delete:
        return QStringLiteral("Delete");
    case Qt::Key_Tab:
    case Qt::Key_Backtab:
        return QStringLiteral("Tab");
    case Qt::Key_Escape:
        return QStringLiteral("Escape");
    case Qt::Key_Left:
        return QStringLiteral("ArrowLeft");
    case Qt::Key_Right:
        return QStringLiteral("ArrowRight");
    case Qt::Key_Up:
        return QStringLiteral("ArrowUp");
    case Qt::Key_Down:
        return QStringLiteral("ArrowDown");
    case Qt::Key_Home:
        return QStringLiteral("Home");
    case Qt::Key_End:
        return QStringLiteral("End");
    case Qt::Key_PageUp:
        return QStringLiteral("PageUp");
    case Qt::Key_PageDown:
        return QStringLiteral("PageDown");
    default:
        return {};
    }
}

// Whether the emulator types `text`: printable ASCII only (its API drops
// any other character).
bool typable(const QString &text)
{
    if (text.isEmpty())
        return false;
    for (const QChar c : text) {
        if (c.unicode() < 0x20 || c.unicode() > 0x7e)
            return false;
    }
    return true;
}

// For typeText(): whether `c` is one it types, printable ASCII, or a line
// break or a tab, which press a key.
bool typableCharacter(QChar c)
{
    return (c.unicode() >= 0x20 && c.unicode() <= 0x7e) || c == u'\n' || c == u'\r' || c == u'\t';
}

// The pressKey() keys: their W3C names, as the emulator's API takes them,
// and Android's key codes, as its input command does (KeyEvent).
struct KeyNames
{
    const char *name;
    int code;
};
const KeyNames keyNames[] = {
    {"Enter", 66}, {"Tab", 61}, {"Escape", 111}, {"Backspace", 67}, {"Delete", 112},
    {"ArrowUp", 19}, {"ArrowDown", 20}, {"ArrowLeft", 21}, {"ArrowRight", 22}};

// `text` as one word of Android's shell: quoted, a quote in it closed,
// escaped and opened again.
QString shellWord(const QString &text)
{
    QString quoted = text;
    quoted.replace(QLatin1Char('\''), QLatin1String("'\\''"));
    return QLatin1Char('\'') + quoted + QLatin1Char('\'');
}

// The command line of Android's shell that types `text`, typable: `input
// text`, each space written %s, which the command turns into a space; Enter
// and Tab by their key codes. A '%' typed before an 's' would be read with it
// as a space, so the two go to two commands. In order, each run once the
// one before it is done.
QString inputCommands(const QString &text)
{
    QStringList commands;
    QString run;
    bool percentLast = false;   // run ends with a '%' typed
    const auto flush = [&] {
        if (!run.isEmpty())
            commands.append(QStringLiteral("input text ") + shellWord(run));
        run.clear();
        percentLast = false;
    };
    for (qsizetype i = 0; i < text.size(); ++i) {
        const QChar c = text.at(i);
        if (c == u'\r' && i + 1 < text.size() && text.at(i + 1) == u'\n')
            continue;   // "\r\n" is one line break
        if (c == u'\n' || c == u'\r' || c == u'\t') {
            flush();
            commands.append(QStringLiteral("input keyevent %1").arg(c == u'\t' ? 61 : 66));
            continue;
        }
        if (c == u's' && percentLast)
            flush();
        run += c == u' ' ? QStringLiteral("%s") : QString(c);
        percentLast = c == u'%';
    }
    flush();
    return commands.join(QLatin1String(" && "));
}

// Writes `frame` to `path`, making its folder; false with `error` set if it
// could not. Any thread.
bool writePng(const QImage &frame, const QString &path, QString &error)
{
    const QString folder = QFileInfo(path).absolutePath();
    if (!QDir().mkpath(folder)) {
        error = QStringLiteral("Could not create the folder %1").arg(folder);
        return false;
    }
    if (!frame.save(path, "PNG")) {
        error = QStringLiteral("Could not write %1").arg(path);
        return false;
    }
    return true;
}

} // namespace

// ---- the item -------------------------------------------------------------------

AndroidEmulatorView::AndroidEmulatorView(QQuickItem *parent)
    : QQuickItem(parent),
      m_statusMessage(tr("No virtual device is set"))
{
    setFlag(ItemHasContents, true);
    setAcceptedMouseButtons(Qt::LeftButton);
    m_look.setInterval(1000);
    connect(&m_look, &QTimer::timeout, this, [this] {
        look();
        answerFollows();
    });
    m_use.setSingleShot(true);
    connect(&m_use, &QTimer::timeout, this, &AndroidEmulatorView::followIfChanged);
    // A swipe's finger moves at the display's rate, as a hand's is followed.
    m_gestureTimer.setInterval(16);
    connect(&m_gestureTimer, &QTimer::timeout, this, &AndroidEmulatorView::stepGesture);
}

AndroidEmulatorView::~AndroidEmulatorView()
{
    dropConnection();
}

void AndroidEmulatorView::setAvd(const QString &avd)
{
    if (avd == m_avd)
        return;
    m_avd = avd;
    dropConnection();
    clearPicture();
    m_failures = 0;
    if (m_avd.isEmpty())
        setState(NotRunning, tr("No virtual device is set"));
    // Looked for at once, not in up to a second.
    m_look.stop();
    followIfChanged();
    emit avdChanged();
}

void AndroidEmulatorView::setCornerRadius(qreal radius)
{
    if (radius == m_cornerRadius)
        return;
    m_cornerRadius = radius;
    redraw();
    emit cornerRadiusChanged();
}

void AndroidEmulatorView::setActive(bool active)
{
    if (active == m_active)
        return;
    m_active = active;
    followIfChanged();
    redraw();
    emit activeChanged();
}

void AndroidEmulatorView::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged) {
        followIfChanged();
        redraw();
    }
    // The level of the texture a small frame is drawn from (FrameNode)
    // depends on the window's pixels.
    if (change == ItemDevicePixelRatioHasChanged)
        redraw();
}

// Only while shown: a frame that comes for an AI tool alone is not uploaded,
// nor the window drawn for it. The last one is drawn as the item is shown.
void AndroidEmulatorView::redraw()
{
    if (shown())
        update();
}

// While the item is shown, or an AI tool uses the device (follow()), the
// emulator is looked for and at each second, and its frames come; otherwise
// neither, and the last frame stays.
void AndroidEmulatorView::followIfChanged()
{
    if (!following()) {
        m_current = false;
        m_look.stop();
        if (m_link)
            m_link->stopFrames();
        return;
    }
    if (!m_look.isActive()) {
        m_look.start();
        look();
    }
    if (m_link && m_booted && !m_link->following())
        m_link->startFrames(m_panel);
}

void AndroidEmulatorView::follow(bool use, const QJSValue &callback)
{
    const quint64 id = ++m_nextRequest;
    m_follows.emplace(id, callback);
    const int ms = use ? FollowAfterUseMs : FollowAfterLookMs;
    if (m_use.remainingTime() < ms)
        m_use.start(ms);
    // Looked at now, not in up to a second: its emulator may have ended, or
    // one started, since. One that fails is tried again in its own time.
    if (m_link || m_status == NotRunning || m_status == NoSdk)
        m_look.stop();
    followIfChanged();
    // From the event loop, as every answer: now, if nothing is waited for.
    QMetaObject::invokeMethod(this, &AndroidEmulatorView::answerFollows, Qt::QueuedConnection);
    QTimer::singleShot(FollowWaitMs, this, [this, id] {
        const auto it = m_follows.find(id);
        if (it == m_follows.end())
            return;
        const QJSValue late = it->second;
        m_follows.erase(it);
        late.call();
    });
}

// Whether the status, and what is known of the screen, are the device's now:
// nothing asked of its emulator since it is followed is still to come.
bool AndroidEmulatorView::settled() const
{
    if (m_avd.isEmpty())
        return true;
    if (!m_look.isActive())
        return false;
    if (m_link)
        return m_current || (!m_booted && !m_asking);   // it said it boots
    return m_status != Connecting;
}

void AndroidEmulatorView::answerFollows()
{
    if (m_follows.empty() || !settled())
        return;
    // An answer may let go of this item, or call follow() again.
    const std::map<quint64, QJSValue> follows = std::exchange(m_follows, {});
    const QPointer<AndroidEmulatorView> self(this);
    for (const auto &follow : follows) {
        if (self)
            follow.second.call();
    }
}

// Each second while followed: the emulator found and connected to, or still
// running and, until it has booted, asked again.
void AndroidEmulatorView::look()
{
    if (m_link) {
        if (m_emulator.runs()) {
            if (!m_booted && !m_asking) {
                m_asking = true;
                m_link->requestStatus();
            }
            return;
        }
        dropConnection();
        clearPicture();
    }
    const RunningEmulator emulator = RunningEmulator::find(m_avd);
    if (!emulator.valid()) {
        // The SDK is needed to boot it, not to show it once it runs.
        const AndroidSdk sdk = AndroidSdk::find();
        if (!sdk.error.isEmpty())
            setState(NoSdk, sdk.error);
        else
            setState(NotRunning, tr("%1 is not running").arg(m_avd));
        return;
    }
    if (emulator.needsJwt) {
        setState(Failed, tr("%1 was started with -grpc-use-jwt: its gRPC API needs a signed key CRT Plus "
                            "cannot give. Shut it down where it was started, then boot it here").arg(m_avd));
        return;
    }
    if (emulator.grpcPort <= 0) {
        setState(Failed, tr("%1 runs without its gRPC API, which CRT Plus shows it through. Shut it down "
                            "where it was started, then boot it here").arg(m_avd));
        return;
    }
    connectTo(emulator);
}

void AndroidEmulatorView::connectTo(const RunningEmulator &emulator)
{
    m_emulator = emulator;
    m_link = std::make_unique<AndroidEmulatorConnection>(emulator.grpcPort, emulator.token);
    connect(m_link.get(), &AndroidEmulatorConnection::statusReceived, this, &AndroidEmulatorView::takeStatus);
    connect(m_link.get(), &AndroidEmulatorConnection::frameArrived, this, &AndroidEmulatorView::takeFrame);
    connect(m_link.get(), &AndroidEmulatorConnection::inputFailed, this, &AndroidEmulatorView::controlFailed);
    connect(m_link.get(), &AndroidEmulatorConnection::framesEnded, this, [this](const QString &error) {
        // The emulator ended, or its stream failed: looked for again in a
        // second, a failure counted until a frame comes.
        const bool runs = m_emulator.runs();
        dropConnection();
        clearPicture();
        if (!runs) {
            setState(NotRunning, tr("%1 is not running").arg(m_avd));
            answerFollows();
            return;
        }
        ++m_failures;
        setState(m_failures >= 5 && !error.isEmpty() ? Failed : Connecting,
                 error.isEmpty() ? tr("Connecting to %1…").arg(m_avd) : error);
        answerFollows();
    });
    m_booted = false;
    m_asking = true;
    if (m_status != Failed)
        setState(Connecting, tr("Connecting to %1…").arg(m_avd));
    m_link->requestStatus();
}

// Let go of the link, from the event loop: it may be the one calling. What
// was asked of the device and not answered fails: its answers would never
// come through a link let go of.
void AndroidEmulatorView::dropConnection()
{
    m_asking = false;
    m_booted = false;
    m_current = false;
    m_touching = false;
    m_emulator = RunningEmulator();
    m_gestureTimer.stop();
    m_gesture.reset();
    m_turns.clear();
    failAllRequests(tr("The device's screen is no longer live"));
    if (!m_link)
        return;
    AndroidEmulatorConnection *link = m_link.release();
    link->disconnect(this);
    link->stopFrames();
    link->deleteLater();
}

void AndroidEmulatorView::takeStatus(bool ok, const AndroidEmulatorConnection::Status &status, const QString &error)
{
    m_asking = false;
    if (!ok) {
        // As while it starts, its gRPC API not up yet: tried again in a
        // second, failed once that has gone on for five.
        dropConnection();
        if (++m_failures >= 5)
            setState(Failed, error);
        answerFollows();
        return;
    }
    if (!status.booted) {
        setState(Connecting, tr("%1 is booting…").arg(m_avd));
        answerFollows();
        return;
    }
    m_booted = true;
    m_panel = status.panel;
    if (status.keyboard != m_keyboard) {
        m_keyboard = status.keyboard;
        emit keyboardChanged();
    }
    setState(Connecting, tr("Waiting for the screen of %1…").arg(m_avd));
    if (following())
        m_link->startFrames(m_panel);
}

void AndroidEmulatorView::takeFrame()
{
    if (!m_link)
        return;
    const AndroidEmulatorConnection::Frame frame = m_link->frame();
    if (frame.size.isEmpty())
        return;
    m_file = m_link->frameFile();
    m_current = true;
    ++m_frameCount;
    const auto orientation = Orientation(frame.rotation);
    if (frame.size != m_screenSize || orientation != m_orientation) {
        m_screenSize = frame.size;
        m_orientation = orientation;
        emit screenSizeChanged();
    }
    m_failures = 0;
    setState(Live, QString());
    redraw();
    // A turn is done once a frame comes turned as it asked. Answered after
    // the loop: an answer may let go of this item.
    QList<quint64> turned;
    for (auto it = m_turns.begin(); it != m_turns.end();) {
        if (it->second == int(m_orientation)) {
            turned.append(it->first);
            it = m_turns.erase(it);
        } else {
            ++it;
        }
    }
    const QPointer<AndroidEmulatorView> self(this);
    for (const quint64 id : std::as_const(turned)) {
        if (self)
            finishRequest(id, true, QString());
    }
    if (self)
        answerFollows();
}

void AndroidEmulatorView::clearPicture()
{
    m_file.reset();
    ++m_frameCount;
    if (!m_screenSize.isEmpty()) {
        m_screenSize = QSize();
        emit screenSizeChanged();
    }
    redraw();
}

void AndroidEmulatorView::setState(Status status, const QString &message)
{
    if (status == m_status && message == m_statusMessage)
        return;
    m_status = status;
    m_statusMessage = message;
    emit statusChanged();
}

// Where the screen is drawn, as it is seen: fitted in the item, centred,
// keeping its proportions.
QRectF AndroidEmulatorView::screenRect() const
{
    if (m_screenSize.isEmpty() || width() <= 0 || height() <= 0)
        return {};
    const QSizeF fitted = QSizeF(m_screenSize).scaled(size(), Qt::KeepAspectRatio);
    return QRectF(QPointF((width() - fitted.width()) / 2, (height() - fitted.height()) / 2), fitted);
}

QSGNode *AndroidEmulatorView::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    // Render thread, the GUI thread blocked. The frame is turned already as
    // the device is held, so it is drawn as it comes.
    auto *node = static_cast<FrameNode *>(oldNode);
    const QRectF rect = screenRect();
    if (!m_file || rect.isEmpty()) {
        delete node;
        return nullptr;
    }
    if (!node)
        node = new FrameNode(window());
    const qreal scale = rect.width() * window()->effectiveDevicePixelRatio() / qreal(m_screenSize.width());
    if (!node->setFrame(m_file, m_screenSize, m_frameCount, rect, m_cornerRadius, scale)) {
        delete node;
        return nullptr;
    }
    return node;
}

// Where `position` in the item is on the panel upright, in its pixels, held
// to its edges; where the finger was when the screen is not drawn.
QPointF AndroidEmulatorView::onPanel(QPointF position) const
{
    const QRectF rect = screenRect();
    if (rect.isEmpty() || m_panel.isEmpty())
        return m_touchPoint;
    const QPointF ratio = toPanel(m_orientation, ratioIn(rect, position));
    return QPointF(ratio.x() * (m_panel.width() - 1), ratio.y() * (m_panel.height() - 1));
}

void AndroidEmulatorView::mousePressEvent(QMouseEvent *event)
{
    if (m_status != Live || !m_link || m_panel.isEmpty() || !screenRect().contains(event->position())) {
        event->ignore();
        return;
    }
    // The keys typed next go to the device.
    forceActiveFocus(Qt::MouseFocusReason);
    m_touching = true;
    m_touchPoint = onPanel(event->position());
    m_link->touch(AndroidEmulatorConnection::TouchPhase::Down, m_touchPoint);
    emit inputSent();
}

void AndroidEmulatorView::mouseMoveEvent(QMouseEvent *event)
{
    if (!m_touching || !m_link) {
        event->ignore();
        return;
    }
    m_touchPoint = onPanel(event->position());
    m_link->touch(AndroidEmulatorConnection::TouchPhase::Move, m_touchPoint);
}

void AndroidEmulatorView::mouseReleaseEvent(QMouseEvent *event)
{
    if (!m_touching) {
        event->ignore();
        return;
    }
    m_touchPoint = onPanel(event->position());
    endTouch();
}

void AndroidEmulatorView::mouseUngrabEvent()
{
    if (m_touching)
        endTouch();
}

void AndroidEmulatorView::endTouch()
{
    m_touching = false;
    if (m_link)
        m_link->touch(AndroidEmulatorConnection::TouchPhase::Up, m_touchPoint);
}

void AndroidEmulatorView::keyPressEvent(QKeyEvent *event)
{
    // Command (Qt's Control on the Mac) and Control (Qt's Meta) are the
    // Mac's: its menus' shortcuts and the app's own keys.
    if (event->modifiers() & (Qt::ControlModifier | Qt::MetaModifier)) {
        event->ignore();
        return;
    }
    const QString name = keyName(event->key());
    const QString text = event->text();
    if (m_status != Live || !m_link || (name.isEmpty() && !typable(text))) {
        event->ignore();
        return;
    }
    event->accept();
    if (!m_keyboard) {
        emit noKeyboard();
        return;
    }
    if (!name.isEmpty())
        m_link->pressKey(name);
    else
        m_link->typeText(text);
    emit inputSent();
}

void AndroidEmulatorView::pressButton(Button button, const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    if (m_status != Live || !m_link) {
        failRequest(id, tr("The device's screen is not live"));
        return;
    }
    emit inputSent();
    // Android's own key codes (KeyEvent): the power and volume buttons
    // always go through adb, which was measured to press them; the API's
    // names for them were not.
    static const char *const codes[] = {"KEYCODE_BACK", "KEYCODE_HOME", "KEYCODE_APP_SWITCH",
                                        "KEYCODE_POWER", "KEYCODE_VOLUME_UP", "KEYCODE_VOLUME_DOWN"};
    if (!m_keyboard || button >= Power) {
        // A device without a keyboard takes no key through the emulator's
        // API, not even its system keys (measured).
        runOnDevice(id, QStringLiteral("input keyevent ") + QLatin1String(codes[button]));
        return;
    }
    static const char *const names[] = {"GoBack", "GoHome", "AppSwitch"};
    const QPointer<AndroidEmulatorView> view(this);
    m_link->pressKey(QString::fromLatin1(names[button]), [view, id](const QString &error) {
        if (view)
            view->finishRequest(id, error.isEmpty(), error);
    });
}

// Runs `command` on the device's shell through adb for request `id`, and
// answers it with how that went.
void AndroidEmulatorView::runOnDevice(quint64 id, const QString &command)
{
    runAndroidShell(this, m_emulator.consolePort, command,
                    [this, id](const QString &error) { finishRequest(id, error.isEmpty(), error); });
}

// Where `point`, in pixels of the screen as it is seen, is on the panel
// upright, in its pixels, held to its edges.
QPointF AndroidEmulatorView::seenOnPanel(QPointF point) const
{
    const QPointF ratio = toPanel(m_orientation, QPointF(point.x() / m_screenSize.width(),
                                                         point.y() / m_screenSize.height()));
    return QPointF(std::clamp(ratio.x() * m_panel.width(), 0.0, m_panel.width() - 1.0),
                   std::clamp(ratio.y() * m_panel.height(), 0.0, m_panel.height() - 1.0));
}

void AndroidEmulatorView::tap(qreal x, qreal y, const QJSValue &callback)
{
    // A swipe that goes nowhere, lifted at 50 ms as SimulatorView's tap.
    swipe(x, y, x, y, 50, callback);
}

void AndroidEmulatorView::swipe(qreal fromX, qreal fromY, qreal toX, qreal toY, int durationMs,
                                const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    const QRectF screen(QPointF(0, 0), QSizeF(m_screenSize));
    const QPointF from(fromX, fromY), to(toX, toY);
    QString error;
    if (m_status != Live || !m_current || m_panel.isEmpty() || m_screenSize.isEmpty())
        error = tr("The device's screen is not live");
    else if (durationMs < 0 || durationMs > MaxGestureMs)
        error = tr("A gesture takes 0 to %1 ms").arg(MaxGestureMs);
    else if (!(fromX >= 0 && fromX <= screen.width() && fromY >= 0 && fromY <= screen.height()
               && toX >= 0 && toX <= screen.width() && toY >= 0 && toY <= screen.height()))
        error = tr("The point is outside the screen, which is %1 by %2 points")
                    .arg(m_screenSize.width())
                    .arg(m_screenSize.height());
    else if (m_gesture)
        error = tr("Another gesture is under way on the device");
    if (!error.isEmpty()) {
        failRequest(id, error);
        return;
    }
    m_gesture = std::make_unique<Gesture>();
    m_gesture->id = id;
    m_gesture->from = seenOnPanel(from);
    m_gesture->to = seenOnPanel(to);
    m_gesture->durationMs = durationMs;
    m_gesture->error = std::make_shared<QString>();
    // A finger down that is not taken fails the gesture, answered as it ends.
    std::shared_ptr<QString> failed = m_gesture->error;
    m_link->touch(AndroidEmulatorConnection::TouchPhase::Down, m_gesture->from, [failed](const QString &error) {
        if (failed->isEmpty())
            *failed = error;
    });
    m_gesture->clock.start();
    m_gestureTimer.start();
    emit inputSent();
}

// Each step of a gesture: its finger moved on, along a straight line, and at
// its end lifted, the gesture answered once the device has that.
void AndroidEmulatorView::stepGesture()
{
    if (!m_gesture || !m_link) {
        m_gestureTimer.stop();
        return;
    }
    Gesture &gesture = *m_gesture;
    const qint64 elapsed = gesture.clock.elapsed();
    const bool moves = gesture.from != gesture.to;
    if (elapsed < gesture.durationMs) {
        if (moves) {
            const qreal t = qreal(elapsed) / gesture.durationMs;
            m_link->touch(AndroidEmulatorConnection::TouchPhase::Move, gesture.from + (gesture.to - gesture.from) * t);
        }
        return;
    }
    m_gestureTimer.stop();
    if (moves)
        m_link->touch(AndroidEmulatorConnection::TouchPhase::Move, gesture.to);
    const quint64 id = gesture.id;
    const std::shared_ptr<QString> failed = gesture.error;
    const QPointer<AndroidEmulatorView> view(this);
    m_link->touch(AndroidEmulatorConnection::TouchPhase::Up, gesture.to, [view, id, failed](const QString &error) {
        if (!view)
            return;
        const QString first = !failed->isEmpty() ? *failed : error;
        view->finishRequest(id, first.isEmpty(), first);
    });
    // The next gesture may start: the device has this one's inputs in order.
    m_gesture.reset();
}

void AndroidEmulatorView::rotateLeft(const QJSValue &callback)
{
    // Left is the next of Orientation's, which turn the device on to the
    // left (LandscapeLeft: its top on the left).
    turn((int(m_orientation) + 1) % 4, callback);
}

void AndroidEmulatorView::rotateRight(const QJSValue &callback)
{
    turn((int(m_orientation) + 3) % 4, callback);
}

void AndroidEmulatorView::turn(int rotation, const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    if (m_status != Live || !m_current) {
        failRequest(id, tr("The device's screen is not live"));
        return;
    }
    emit inputSent();
    const QPointer<AndroidEmulatorView> view(this);
    m_link->rotate(rotation, [view, id, rotation](const QString &error) {
        if (!view)
            return;
        if (!error.isEmpty()) {
            view->finishRequest(id, false, error);
            return;
        }
        if (int(view->m_orientation) == rotation) {
            view->finishRequest(id, true, QString());
            return;
        }
        // Answered by the first frame turned so (takeFrame()), else taken
        // as done: a screen that is off sends no frame.
        view->m_turns[id] = rotation;
        QTimer::singleShot(3000, view, [view, id] {
            if (view->m_turns.erase(id) > 0)
                view->finishRequest(id, true, QString());
        });
    });
}

void AndroidEmulatorView::typeText(const QString &text, const QJSValue &callback)
{
    startKeys(text, -1, 0, callback);
}

void AndroidEmulatorView::pressKey(Key key, int times, const QJSValue &callback)
{
    startKeys(QString(), key, times, callback);
}

int AndroidEmulatorView::untypableAt(const QString &text) const
{
    for (qsizetype i = 0; i < text.size(); ++i) {
        if (!typableCharacter(text.at(i)))
            return int(i);
    }
    return -1;
}

// `text` typed, or `key`, a Key, pressed `times` times when it is not -1:
// through the emulator's API, one call for each key and each character,
// paced (AndroidEmulatorConnection::typeText()),
// answered once the device has the last; or, for a device without a
// keyboard, which takes none of them, by Android's input command, in one
// run of adb.
void AndroidEmulatorView::startKeys(const QString &text, int key, int times, const QJSValue &callback)
{
    const quint64 id = addRequest(callback);
    QString error;
    if (m_status != Live || !m_link)
        error = tr("The device's screen is not live");
    else if (key >= 0 && (key > RightKey || times < 1 || times > MaxKeyTimes))
        error = key > RightKey ? tr("The keyboard has no such key") : tr("A key is pressed 1 to %1 times").arg(MaxKeyTimes);
    else if (key < 0 && text.isEmpty())
        error = tr("There is nothing to type");
    else if (const int at = key < 0 ? untypableAt(text) : -1; at >= 0)
        error = tr("The device types only printable ASCII, line breaks and tabs: the character at %1 of the text "
                   "is none of them").arg(at);
    if (!error.isEmpty()) {
        failRequest(id, error);
        return;
    }
    emit inputSent();
    if (!m_keyboard) {
        runOnDevice(id, key >= 0 ? QStringLiteral("input keyevent") + QStringLiteral(" %1").arg(keyNames[key].code)
                                                                              .repeated(times)
                                 : inputCommands(text));
        return;
    }
    // The calls, in order: runs of text, and the keys a line break or a tab
    // presses, or `key` `times` times.
    QList<std::pair<bool, QString>> calls;   // (a key, its name) or (text, the run)
    if (key >= 0) {
        for (int i = 0; i < times; ++i)
            calls.append({true, QString::fromLatin1(keyNames[key].name)});
    } else {
        QString run;
        for (qsizetype i = 0; i < text.size(); ++i) {
            const QChar c = text.at(i);
            if (c == u'\r' && i + 1 < text.size() && text.at(i + 1) == u'\n')
                continue;
            if (c == u'\n' || c == u'\r' || c == u'\t') {
                if (!run.isEmpty())
                    calls.append({false, run});
                run.clear();
                calls.append({true, QString::fromLatin1(c == u'\t' ? "Tab" : "Enter")});
            } else {
                run += c;
            }
        }
        if (!run.isEmpty())
            calls.append({false, run});
    }
    // The first not taken, shared with every answer; the last answers.
    const auto failed = std::make_shared<QString>();
    const QPointer<AndroidEmulatorView> view(this);
    for (qsizetype i = 0; i < calls.size(); ++i) {
        const bool last = i == calls.size() - 1;
        AndroidEmulatorConnection::Sent sent = [view, id, failed, last](const QString &error) {
            if (failed->isEmpty())
                *failed = error;
            if (last && view)
                view->finishRequest(id, failed->isEmpty(), *failed);
        };
        if (calls[i].first)
            m_link->pressKey(calls[i].second, std::move(sent));
        else
            m_link->typeText(calls[i].second, std::move(sent));
    }
}

void AndroidEmulatorView::saveScreenshot(const QJSValue &callback)
{
    // A folder of CRT Plus's own in the user's temp folder, which macOS
    // empties of old files by itself, as SimulatorView's are.
    QString folder;
    @autoreleasepool {
        folder = QDir(QString::fromNSString(NSTemporaryDirectory())).filePath(QStringLiteral("CRTPlus"));
    }
    const QString path = QDir(folder).filePath(
        QStringLiteral("android-%1-%2.png")
            .arg(QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz")),
                 QUuid::createUuid().toString(QUuid::Id128).left(8)));
    writeFrame(addRequest(callback), path, true);
}

void AndroidEmulatorView::saveScreenshotToDesktop(const QJSValue &callback)
{
    // Named as a simulated device's screenshot is (SimulatorDevices::
    // screenshot), in a name the file system takes.
    QString name = m_avd;
    name.replace(QLatin1Char('/'), QLatin1Char('-')).replace(QLatin1Char(':'), QLatin1Char('-'));
    const QString base = QStringLiteral("Android Screenshot - %1%2")
                             .arg(name.isEmpty() ? QString() : name + QStringLiteral(" - "),
                                  QDateTime::currentDateTime().toString(QStringLiteral("yyyy-MM-dd 'at' HH.mm.ss")));
    const QDir desktop(QStandardPaths::writableLocation(QStandardPaths::DesktopLocation));
    QString path = desktop.filePath(base + QStringLiteral(".png"));
    for (int n = 2; QFileInfo::exists(path); ++n)
        path = desktop.filePath(QStringLiteral("%1 (%2).png").arg(base).arg(n));
    writeFrame(addRequest(callback), path, false);
}

// Writes the frame shown now to `path` for request `id`, answered with its
// path, and with `sizes` its size and the screen's in points.
void AndroidEmulatorView::writeFrame(quint64 id, const QString &path, bool sizes)
{
    const QSize size = m_screenSize;
    if (m_status != Live || !m_current || !m_file || size.isEmpty()
        || qsizetype(size.width()) * size.height() * 4 > m_file->length()) {
        failRequest(id, tr("The device's screen is not live"));
        return;
    }
    // Copied now, from the file the emulator writes its frames to: as it
    // is seen, its rows from the top, RGBA, its alpha taken as opaque, as
    // the picture draws it. The emulator may write the next frame
    // meanwhile, as the picture's own upload may tear (FrameNode).
    const QImage frame = QImage(m_file->data(), size.width(), size.height(), qsizetype(size.width()) * 4,
                                QImage::Format_RGBX8888).copy();
    const QPointer<AndroidEmulatorView> view(this);
    // A block captures a reference as a reference: the caller's string
    // would be gone by the time it runs (measured: the heap corrupted).
    const QString file = path;
    // Encoded off the GUI thread.
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        QString error;
        const bool ok = !frame.isNull() && writePng(frame, file, error);
        if (frame.isNull())
            error = QStringLiteral("The screen's frame could not be read");
        // The item lives on the GUI thread, so whether it still does is
        // asked there.
        QMetaObject::invokeMethod(
            QCoreApplication::instance(),
            [view, id, ok, error, file, size, sizes] {
                if (!view)
                    return;
                QVariantMap result;
                if (ok) {
                    result.insert(QStringLiteral("path"), file);
                    if (sizes) {
                        result.insert(QStringLiteral("width"), size.width());
                        result.insert(QStringLiteral("height"), size.height());
                        result.insert(QStringLiteral("pointWidth"), size.width());
                        result.insert(QStringLiteral("pointHeight"), size.height());
                    }
                }
                view->finishRequest(id, ok, error, result);
            },
            Qt::QueuedConnection);
    });
}

// Keeps `callback` until the request it is for is answered (finishRequest()).
quint64 AndroidEmulatorView::addRequest(const QJSValue &callback)
{
    const quint64 id = ++m_nextRequest;
    m_requests.emplace(id, callback);
    return id;
}

// Answers request `id` with `error` from the event loop, as the device's
// answers come, never from within the call that made it.
void AndroidEmulatorView::failRequest(quint64 id, const QString &error)
{
    QMetaObject::invokeMethod(this, [this, id, error] { finishRequest(id, false, error); }, Qt::QueuedConnection);
}

void AndroidEmulatorView::failAllRequests(const QString &error)
{
    for (const auto &request : m_requests)
        failRequest(request.first, error);
}

void AndroidEmulatorView::finishRequest(quint64 id, bool ok, const QString &error, const QVariantMap &result)
{
    const auto it = m_requests.find(id);
    if (it == m_requests.end())
        return;   // answered already
    const QJSValue callback = it->second;
    m_requests.erase(it);
    QJSEngine *engine = qjsEngine(this);
    if (callback.isCallable() && engine)
        callback.call({QJSValue(ok), QJSValue(error), engine->toScriptValue(result)});
    else if (!callback.isCallable() && !ok)
        emit controlFailed(error);
}
