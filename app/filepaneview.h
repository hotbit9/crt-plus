// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef FILEPANEVIEW_H
#define FILEPANEVIEW_H

#include <QByteArray>
#include <QColor>
#include <QElapsedTimer>
#include <QImage>
#include <QList>
#include <QMetaObject>
#include <QObject>
#include <QQuickItem>
#include <QRectF>
#include <QString>
#include <QStringList>
#include <QVariantList>

#include <atomic>
#include <memory>

class QTimer;

Q_FORWARD_DECLARE_OBJC_CLASS(CRTFilePaneHost);
Q_FORWARD_DECLARE_OBJC_CLASS(NSData);

/// A file in a pane: a QML item that owns a native view (AppKit's own) and
/// keeps it over the item's place in the window, as NativeWebView keeps a page.
///
/// What the file is decides what shows, read from its first bytes and its
/// type (UTType), not from its name alone:
///   text and code: an editor (NSTextView), line numbers, syntax colours of
///     the lines in view, the find bar, undo, word wrap; JSON and XML can be
///     formatted, JSON validated;
///   a PDF: PDFKit's view, with page thumbnails and a search field;
///   a picture (PNG, JPEG, GIF, animated ones too, HEIC, WebP, TIFF, BMP,
///     ICO): fitted, at actual size, or zoomed with a pinch;
///   SVG and HTML: rendered by WebKit, with no scripts and nothing from the
///     network, or their source in the editor;
///   anything else: Quick Look, read-only; one Quick Look cannot show (a
///     program, a file of an unknown kind) says so.
/// A file over EditableLimit opens read-only, and one over OpenLimit not at
/// all. A text with lines so long that macOS would hold the app up laying
/// them out is shown with them in parts, read-only: what is shown then is not
/// the file's text, and is never saved. An edit that would make a text's lines
/// so long is refused, all of it. A text with hidden characters that can show
/// it out of order says so.
///
/// The text keeps the encoding it was read in (UTF-8, or UTF-16 or UTF-8
/// with a byte order mark, which it keeps; else Windows Latin 1) and the line
/// endings it had (the first one found, LF, CRLF or CR), which are LF while
/// it is edited and written back as found.
///
/// The file is watched on disk: changed there with no edits here, it is read
/// again, the caret and the selection kept; with edits, a bar offers Reload
/// or Keep Mine. Text then scrolls to what changed, the first place of
/// several or the end of what was added after the last line, unless some of
/// it is in view or the person is busy in the pane: scrolled, clicked, typed
/// or moved the caret there in the last five seconds, holds a mouse button
/// in it, has the keyboard in the find bar or text selected. So it does for
/// an AI tool's edit (agentEdit). A save over what another program wrote
/// there since the text was last read or saved asks first, unless Keep Mine
/// was chosen for it: Save Anyway, Reload or Cancel.
///
/// The file shown is the one its path led to as it was opened, through symbolic
/// links or none. Should one put on the way since lead the path to another
/// file, a bar says so, and what is there is read only by the person's Reload,
/// which makes the pane theirs (personOpenedFile): an AI tool that has it was
/// given the file opened, no other.
///
/// The native view is over the whole Qt Quick scene: nothing QML draws covers
/// it, so while something is drawn over the item set `frozen`, which shows a
/// still picture of it in the scene instead. It follows the item's effective
/// visibility, `nativeOpacity` dims it, and Option alone held over
/// `optionGripAreas` hands the pointer to the scene, as a page does.
///
/// Keyboard: the view has the keyboard only while this item has QML active
/// focus. A click in it emits `pageFocused`; the pane answers with
/// forceActiveFocus() on this item. While it has the keyboard, Command-S, -Z,
/// -X, -C, -V, -A, -F, -G, -L and -E are the editor's (and Shift-Command-S,
/// -Z, -G, Option-Command-F); any other Command key goes on to Qt, so the
/// app's shortcuts still work.
class FilePaneView : public QQuickItem
{
    Q_OBJECT
    /// The file shown, absolute; "" for a new file not saved yet.
    Q_PROPERTY(QString path READ path NOTIFY pathChanged)
    /// Its name, or "Untitled" for a new file.
    Q_PROPERTY(QString title READ title NOTIFY pathChanged)
    /// What shows: "text", "pdf", "image", "web", "quicklook", "binary"
    /// (cannot be shown), "missing" (no such file), "" before anything does.
    Q_PROPERTY(QString kind READ kind NOTIFY kindChanged)
    /// The editor's syntax, one of languageNames' in filepaneview.mm ("json",
    /// "plain"...); "" for what is not text.
    Q_PROPERTY(QString language READ language NOTIFY kindChanged)
    /// The text has edits not saved.
    Q_PROPERTY(bool modified READ modified NOTIFY modifiedChanged)
    /// The text can be edited: shown, and not opened read-only.
    Q_PROPERTY(bool editable READ editable NOTIFY kindChanged)
    /// An SVG or HTML file: it can show rendered (previewShown) or as text.
    Q_PROPERTY(bool canPreview READ canPreview NOTIFY kindChanged)
    Q_PROPERTY(bool previewShown READ previewShown WRITE setPreviewShown NOTIFY kindChanged)
    Q_PROPERTY(bool wordWrap READ wordWrap WRITE setWordWrap NOTIFY wordWrapChanged)
    Q_PROPERTY(bool lineNumbers READ lineNumbers WRITE setLineNumbers NOTIFY lineNumbersChanged)

    /// The editor's font: `fontFamily`, taken from `fontSource` when it is
    /// given (a font file, or one in the app's resources, ":/..."), at
    /// `fontSize` points; the system's monospaced font when neither is found.
    Q_PROPERTY(QString fontFamily READ fontFamily WRITE setFontFamily NOTIFY appearanceChanged)
    Q_PROPERTY(QString fontSource READ fontSource WRITE setFontSource NOTIFY appearanceChanged)
    Q_PROPERTY(qreal fontSize READ fontSize WRITE setFontSize NOTIFY appearanceChanged)
    Q_PROPERTY(QColor textColor READ textColor WRITE setTextColor NOTIFY appearanceChanged)
    Q_PROPERTY(QColor backgroundColor READ backgroundColor WRITE setBackgroundColor NOTIFY appearanceChanged)
    /// Settings > Editor: by a group's key (FilePanes::colourGroups), the
    /// colour theme of its files' text (a FilePanes::colourThemes id), the
    /// background (as backgroundChoice) and the colour a "custom" one is.
    /// A group not there has "profile" for both.
    Q_PROPERTY(QVariantMap groupThemes READ groupThemes WRITE setGroupThemes NOTIFY appearanceChanged)
    Q_PROPERTY(QVariantMap groupBackgrounds READ groupBackgrounds WRITE setGroupBackgrounds NOTIFY appearanceChanged)
    Q_PROPERTY(QVariantMap groupCustomBackgrounds READ groupCustomBackgrounds WRITE setGroupCustomBackgrounds
                   NOTIFY appearanceChanged)
    /// The text's background: "profile" (the profile's), "dark" or "light"
    /// (the theme's), "auto" (either, as macOS's appearance is), "custom"
    /// (customBackground). Its group's, unless set for the file, which is
    /// kept while the app runs, not saved.
    Q_PROPERTY(QString backgroundChoice READ backgroundChoice WRITE setBackgroundChoice NOTIFY appearanceChanged)
    /// The colour a "custom" background is: set, the file's, and its
    /// background "custom".
    Q_PROPERTY(QColor customBackground READ customBackground WRITE setCustomBackground NOTIFY appearanceChanged)

    /// As NativeWebView's: a still picture in the scene instead of the native
    /// view, which is hidden once a frame holding the picture is shown.
    Q_PROPERTY(bool frozen READ frozen WRITE setFrozen NOTIFY frozenChanged)
    Q_PROPERTY(qreal nativeOpacity READ nativeOpacity WRITE setNativeOpacity NOTIFY nativeOpacityChanged)
    /// Where Option alone is the scene's, in the item (NativeWebView's).
    Q_PROPERTY(QVariantList optionGripAreas READ optionGripAreas WRITE setOptionGripAreas NOTIFY optionGripAreasChanged)
    /// The native view's corners, cut as the pane's are.
    Q_PROPERTY(qreal cornerRadius READ cornerRadius WRITE setCornerRadius NOTIFY cornerRadiusChanged)
    /// A PDF's page thumbnails beside it (in a pane wide enough).
    Q_PROPERTY(bool sidebarShown READ sidebarShown WRITE setSidebarShown NOTIFY sidebarShownChanged)
    /// The file explorer at the pane's left (fileexplorer.mm): whether it is
    /// shown, its width, and the folder at its top, "" until it has one.
    /// Each the pane's own, kept with its layout (SplitPane's
    /// captureSplitTree). Set, it shows or goes at once, as a layout
    /// restored wants it; toggleExplorer slides it.
    Q_PROPERTY(bool explorerShown READ explorerShown WRITE setExplorerShown NOTIFY explorerChanged)
    Q_PROPERTY(qreal explorerWidth READ explorerWidth WRITE setExplorerWidth NOTIFY explorerChanged)
    Q_PROPERTY(QString explorerRoot READ explorerRoot WRITE setExplorerRoot NOTIFY explorerChanged)

public:
    /// A file over this opens read-only.
    static constexpr qint64 EditableLimit = 10 * 1024 * 1024;
    /// A text over this is not shown: a message says so.
    static constexpr qint64 OpenLimit = 100 * 1024 * 1024;
    /// How long the file's events on disk settle before it is looked at, in
    /// milliseconds.
    static constexpr int DiskSettle = 150;
    /// How long after a read-only text was read a change of its file waits to
    /// be read too, in milliseconds.
    static constexpr int LargeReload = 10000;
    /// How long a PDF or a picture may take to open, in milliseconds: macOS
    /// looks through the whole of a damaged PDF for its pages, 14 s a
    /// gigabyte, and takes half a minute for a TIFF of 10,000 pages, which can
    /// be a file of 1.4 MB. A message says so past it.
    static constexpr int OpenPatience = 2000;
    /// A picture whose file is over this, or that takes more decoded, at four
    /// channels, is not shown: a message says so. The largest photos cameras
    /// take fit.
    static constexpr qint64 PictureLimit = 1280 * 1024 * 1024;

    explicit FilePaneView(QQuickItem *parent = nullptr);
    ~FilePaneView() override;

    QString path() const { return m_path; }
    QString title() const;
    QString kind() const { return m_kind; }
    QString language() const { return m_language; }
    bool modified() const { return m_modified; }
    bool editable() const;
    bool canPreview() const { return m_canPreview; }
    bool previewShown() const { return m_previewShown; }
    void setPreviewShown(bool on);
    bool wordWrap() const { return m_wordWrap; }
    void setWordWrap(bool on);
    bool lineNumbers() const { return m_lineNumbers; }
    void setLineNumbers(bool on);

    QString fontFamily() const { return m_fontFamily; }
    void setFontFamily(const QString &family);
    QString fontSource() const { return m_fontSource; }
    void setFontSource(const QString &source);
    qreal fontSize() const { return m_fontSize; }
    void setFontSize(qreal size);
    QColor textColor() const { return m_textColor; }
    void setTextColor(const QColor &color);
    QColor backgroundColor() const { return m_backgroundColor; }
    void setBackgroundColor(const QColor &color);
    QVariantMap groupThemes() const { return m_groupThemes; }
    void setGroupThemes(const QVariantMap &themes);
    QVariantMap groupBackgrounds() const { return m_groupBackgrounds; }
    void setGroupBackgrounds(const QVariantMap &backgrounds);
    QVariantMap groupCustomBackgrounds() const { return m_groupCustomBackgrounds; }
    void setGroupCustomBackgrounds(const QVariantMap &colours);
    QString backgroundChoice() const;
    void setBackgroundChoice(const QString &choice);
    QColor customBackground() const;
    void setCustomBackground(const QColor &color);

    bool frozen() const { return m_frozen; }
    void setFrozen(bool on);
    qreal nativeOpacity() const { return m_nativeOpacity; }
    void setNativeOpacity(qreal opacity);
    QVariantList optionGripAreas() const { return m_optionGripAreas; }
    void setOptionGripAreas(const QVariantList &areas);
    qreal cornerRadius() const { return m_cornerRadius; }
    void setCornerRadius(qreal radius);
    bool sidebarShown() const { return m_sidebarShown; }
    void setSidebarShown(bool on);
    bool explorerShown() const { return m_explorerShown; }
    void setExplorerShown(bool on);
    qreal explorerWidth() const { return m_explorerWidth; }
    void setExplorerWidth(qreal width);
    QString explorerRoot() const { return m_explorerRoot; }
    void setExplorerRoot(const QString &root);

    /// Show file `path` (absolute, or starting with ~/), the caret at line
    /// `line` (from 1; 0 leaves it at the top). The file shown before goes,
    /// edits and all: ask first (askToSave).
    Q_INVOKABLE void openFile(const QString &path, int line = 0);
    /// Where a symbolic link leads `path`, for the file shown; "" when none
    /// does.
    Q_INVOKABLE QString linkedTo() const;
    /// An empty text, not saved anywhere yet.
    Q_INVOKABLE void newFile();
    /// The open panel; the file chosen is shown, once the edits of the one
    /// shown are saved or let go (askToSave). False when none was chosen.
    Q_INVOKABLE bool chooseAndOpen();
    /// Writes the text to its file, or, for a new file, to one the save
    /// panel names. Asks first, in an event loop of its own, when another
    /// program changed the file meanwhile: Save Anyway, Reload (read again
    /// as by the notice bar's, nothing written) or Cancel. False when it was
    /// not written (reloaded, cancelled, or failed: the bar says why).
    Q_INVOKABLE bool save();
    Q_INVOKABLE bool saveAs();
    /// Reads the file again (reloadFromDisk), wherever its path leads by now
    /// (followPath): a text's edits there to undo back to, and kept when the
    /// file is gone.
    Q_INVOKABLE void reload();
    /// The find bar (the editor's, or the PDF's search field); `replace`
    /// with the replace field too.
    Q_INVOKABLE void showFind(bool replace = false);
    /// Asks for a line and moves the caret there.
    Q_INVOKABLE void goToLine();
    /// The caret to line `line` (1 on) of the text shown, its edits kept: a
    /// path clicked again with a line, in a file this pane already shows.
    Q_INVOKABLE void showLine(int line);
    /// The caret to the text's place at `scenePos` (the window's scene), as
    /// a click there puts it: an Option-click, which the pane's edge holds
    /// until it is known to be no drag (SplitPane's edgeGrip). False where
    /// no text is shown.
    Q_INVOKABLE bool placeCaretAt(QPointF scenePos);
    /// JSON or XML, indented; the text unchanged and the bar saying where,
    /// when it does not parse.
    Q_INVOKABLE void formatText();
    /// Says in the bar whether the JSON parses, and where it does not, the
    /// caret moved to that line.
    Q_INVOKABLE void validateJson();
    /// The text's size, or a picture's or PDF's zoom, a step up (> 0) or
    /// down (< 0).
    Q_INVOKABLE void zoomBy(int step);
    /// A picture or PDF fitted to the pane; the text at its own size.
    Q_INVOKABLE void zoomToFit();
    /// A picture at one point a pixel, a PDF at 100%.
    Q_INVOKABLE void actualSize();
    Q_INVOKABLE void revealInFinder();
    /// Show Files or Hide Files, as the header's button, the file menu's
    /// item and Shift-Command-E do: the explorer slides in from the pane's
    /// left edge or out to it, unless Reduce Motion is on.
    Q_INVOKABLE void toggleExplorer();
    /// Show Preview or Show Source, as the header's button and the file
    /// menu's item do: the one cross-faded into the other.
    Q_INVOKABLE void togglePreview();
    /// Before the pane, its tab or its window closes, or the app quits: with
    /// edits not saved, asks Save, Don't Save or Cancel. Returns 1 when there
    /// is nothing left to save (saved, or none to), 0 for Don't Save, and -1
    /// for Cancel, or a save that did not happen (save): nothing is to close.
    /// Also -1 while a pane's question is up already.
    Q_INVOKABLE int askToSave();

    /// As NativeWebView's: hidden at once, before its picture is drawn, while
    /// what is over it covers it all.
    Q_INVOKABLE void hideUnderCover();
    /// Gives the keyboard back to Qt if the native view has it.
    void releaseKeyboard();

    // For AI tools (FileTools.js): FILE_LIST, FILE_READ, FILE_SHOW,
    // FILE_EDIT, FILE_SAVE, FILE_RELOAD and FILE_SET (shared/local_protocol.h).
    // Lines and columns count from 1, a column in the line's characters
    // (Unicode code points). Each does what the person's own action does,
    // and leaves the keyboard where it is.

    /// What the pane shows, as FILE_LIST lists it: path ("" for a new file),
    /// title, kind, language and read_only (text only), preview (whether it
    /// shows rendered, for a file that can), dirty, explorer and
    /// explorer_root.
    Q_INVOKABLE QVariantMap agentState() const;
    /// The same and, for text, lines, version (which any change of the text
    /// changes), caret, selection (when there is one) and visible; with
    /// `withText`, lines `fromLine` to `toLine` (0: the last) of the text, its
    /// edits not saved included, cut at `maxChars` UTF-16 units (truncated).
    /// {error} when that cannot be read.
    Q_INVOKABLE QVariantMap agentRead(bool withText, int fromLine, int toLine, int maxChars) const;
    /// FILE_SHOW: the caret to `line`, `column` (0: the line's start), and
    /// the text from there to `endLine`, `endColumn` selected when `endLine`
    /// is given (> 0), scrolled into view as Go to Line scrolls; or with
    /// `topLine` (> 0), that line scrolled to the top instead, which alone
    /// moves no caret. Checked before anything moves: "" when done, else why
    /// not.
    Q_INVOKABLE QString agentShow(int line, int column, int endLine, int endColumn, int topLine);
    /// FILE_EDIT: `text` in place of lines `fromLine` to `toLine`, or, with
    /// `toLine` fromLine - 1, put before line `fromLine` (after the last for
    /// one past it); both 0, in place of the whole text. One step Undo takes
    /// back, the text then modified. `version`, unless negative, must be the
    /// text's (agentRead) still. The caret and the selection stay where they
    /// were, and the text scrolls to the change as after one on disk.
    /// {error}, or {lines, version, from_line, to_line, changed}: the lines
    /// the new text is on now.
    Q_INVOKABLE QVariantMap agentEdit(const QString &text, int fromLine, int toLine, double version);
    /// FILE_SAVE: the text written to its file, or to `path` (absolute) when
    /// given, which is then the file shown, as after Save As, but not through
    /// a symbolic link: the error names where it leads; over a file
    /// there that is not the one shown, or the one shown when another
    /// program changed it since the text was read or saved, only with
    /// `replace`. Never asks. "" when written, else why not.
    Q_INVOKABLE QString agentSave(const QString &path, bool replace);
    /// FILE_RELOAD: the file read again from disk as a change on disk is
    /// (reloadFromDisk): for text, an edit Undo takes back. Not another file
    /// its path leads to by now (followPath). "" when done, else why not.
    Q_INVOKABLE QString agentReload();
    /// FILE_SET: any of `settings`' language, theme, background,
    /// custom_background, zoom, preview, explorer and explorer_root, all
    /// checked first, then set as the status bar, the file menu and the
    /// header set them. "" when done, else why not, nothing then set.
    Q_INVOKABLE QString agentSet(const QVariantMap &settings);

    // Called by the native views.
    void nativeClicked();
    void nativeTextChanged();
    /// An edit was not made: it would have made the text's lines too long to
    /// show whole.
    void nativeEditRefused();
    void nativeUndoStep(int delta);
    void nativeScrolled();
    void nativeImageZoomed();
    /// A pinch zoomed the PDF or picture: its zoom kept (rememberZoom) once
    /// the pinch settles.
    void nativeZoomedByHand();
    void nativeFileEvent();
    void nativeNoticeAction(int which);
    void nativeDropped(const QStringList &paths);
    void nativeSelectionChanged();
    // Called by the file explorer, with paths it has resolved (its own
    // canonicalPath:).
    void nativeExplorerOpen(const QString &path, bool beside);
    void nativeExplorerRootChanged();
    void nativeExplorerMoved(const QString &from, const QString &to);
    void nativeExplorerResized(qreal width);
    bool handleCommandKey(const QString &key, bool shift, bool option);

    /// A line of a status bar item's menu: what it can be set to.
    struct StatusChoice
    {
        enum Kind { Choice, Separator, Header };
        Kind kind = Choice;
        QString title;
        QString value;
        bool checked = false;
        bool enabled = true;
    };
    /// A file as it is on disk at one moment, which a write to it changes:
    /// its inode, size and modification time in nanoseconds.
    struct DiskVersion
    {
        quint64 inode = 0;
        qint64 size = -1;
        qint64 modified = 0;
        bool operator==(const DiskVersion &o) const
        {
            return inode == o.inode && size == o.size && modified == o.modified;
        }
    };
    /// The menu of status bar item `item` (a StatusItem), and what was
    /// chosen in it.
    QList<StatusChoice> statusChoices(int item) const;
    void nativeStatusChoice(int item, const QString &value);
    /// The Tab key's: spaces to the next stop, `indentWidth()` apart, or a tab.
    bool indentsWithSpaces() const { return m_indentSpaces; }
    int indentWidth() const { return m_indentWidth; }
    /// The editor's text is the file's with its long lines cut in parts.
    bool shownInParts() const { return m_inParts; }

signals:
    void pathChanged();
    void kindChanged();
    void modifiedChanged();
    void wordWrapChanged();
    void lineNumbersChanged();
    void appearanceChanged();
    void frozenChanged();
    void nativeOpacityChanged();
    void optionGripAreasChanged();
    void cornerRadiusChanged();
    void sidebarShownChanged();
    void explorerChanged();
    /// A click in the native view: it has the keyboard, or is about to.
    void pageFocused();
    /// Files dropped on the pane after its first, which it opens itself: to
    /// be opened as files opened from outside are (main.qml
    /// openFileFromOutside).
    void filesDropped(const QStringList &paths);
    /// A file the explorer opens beside the pane (Command- or Option-click,
    /// Open in New Pane): in a file pane of its own, as SplitPane's
    /// _openFileBeside opens one.
    void openBeside(const QString &path);
    /// The person puts another file in the pane (its explorer, Open, a file
    /// dropped on it; Reload or Save once its path leads to another), said
    /// before that file is loaded. Not for one an AI tool or a restored layout
    /// opens, nor for the file shown, read again.
    void personOpenedFile();

protected:
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    void updatePolish() override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;

private:
    enum class Notice { None, Changed, Deleted, ReadOnly, Reordered, Message, Error };

    void attachToWindow(QQuickWindow *window);
    void reconnectAncestors();
    void scheduleSync();
    void syncNativeFrame();
    void hideBehindSnapshot();
    void scheduleKeyboardSync();
    void syncKeyboard();
    bool viewHasKeyboard() const;

    /// The file at `path`, which leads to `real`: text is read there.
    void load(const QString &path, const QString &real, bool keepPlace);
    /// openFile, for the person: personOpenedFile() first.
    void openForPerson(const QString &path);
    bool loadText(bool keepPlace, QString *why);
    /// Whether the file's text is in the editor, to save or to lose: shown,
    /// or behind its preview.
    bool holdsText() const;
    /// What the person is told of a text with hidden characters that show
    /// what is around them in another order than the file has it; empty for
    /// others.
    QString reorderedText() const;
    /// The text written to `path`; false, with why in the notice bar and in
    /// `why` when given, when it was not. Over what another program wrote to
    /// the file shown meanwhile only with `replace`: else the person is
    /// asked, or, with `why` given, it is not written.
    bool writeText(const QString &path, QString *why = nullptr, bool replace = false);
    bool changedOnDisk(NSData *data, DiskVersion *now);
    bool askToReplace(const DiskVersion &theirs);
    /// Written to `target`, over any file there (asked about already), which
    /// is the file shown from then on (Save As once its panel is answered).
    bool saveTo(const QString &target, QString *why = nullptr);
    /// The file shown is at `path` from now on, which leads to `real`, the
    /// text and its edits as they are: it was saved there (saveTo), or moved
    /// there (followMove).
    void takePath(const QString &path, const QString &real);
    /// Why an AI tool's text action cannot be done in what is shown: it is
    /// not text.
    QString notTextForAgent() const;
    /// Why the text is read-only, for an AI tool.
    QString readOnlyReason() const;
    void setModified(bool on);
    void setInfo(const QString &info, const QString &label = QString());
    void updateImageInfo();
    void updateStatus();
    void updateCaretStatus();
    void countSoon();
    void showCounts();
    void setTextFormat(unsigned long encoding, bool bom, const QString &ending);
    void detectIndent();
    void applyAppearance(bool text = true);
    /// The notice bar, sliding in or out unless `animated` is false (a
    /// file loaded: what it says comes with the file).
    void showNotice(Notice notice, const QString &text, bool animated = true);
    void clearNotice(bool animated = true);
    void watch();
    void unwatch();
    void checkDisk();
    /// Whether `real`, where the file's path leads now, is another file's
    /// place: neither where the file was as it was opened nor the very place
    /// the path says, where a program may have saved over a link.
    bool isElsewhere(const QString &real) const;
    /// Has the file read again, or known, where its path leads now. Another
    /// file's place (isElsewhere) only for the person, whose pane it is then:
    /// else it is returned, and the file stays the one opened.
    QString followPath(bool byPerson);
    /// The file read again as it is on disk now, the view kept where it is;
    /// for text, as an edit that Undo takes back, scrolled to what changed
    /// when that is out of view and the person is not busy there. With a
    /// preview showing, both the page and the text behind it.
    void reloadFromDisk();
    bool reloadText();
    bool reloadShown();
    void rememberDiskState();
    void goToLineNumber(int line);
    void highlightSoon();
    void highlightVisible();
    void restoreZoom();
    void rememberZoom();
    /// Every text pane's zoom; `animated`, cross-faded (the person's).
    static void setTextZoom(int steps, bool animated = false);
    /// The explorer at the folder of the file shown, unless that is in the
    /// one it is at, the file selected in it; at the last folder it was at
    /// for a new file. Once QML is done setting the explorer's properties.
    void syncExplorerSoon();
    void syncExplorer();
    /// The explorer shown or hidden: sliding when `animated`.
    void showExplorer(bool on, bool animated);
    /// File or folder `from` was renamed `to` (both canonical): the file
    /// shown, if it is that one or in it, is where it went.
    void followMove(const QString &from, const QString &to);
    QString themeChoice() const;
    void keepChosenColours();
    void resolveColours();

    QString m_path;
    // Where that led as the file was opened. Text is read there, with no link on
    // the way; the other kinds are opened by m_path.
    QString m_realPath;
    QString m_textLoadedFor;   // the file the editor's text was read from
    QString m_quickLookType;
    QString m_kind;
    QString m_language;
    // What the view shows, the status bar's last item (setInfo): a PDF's
    // page and zoom, a picture's zoom, a page or picture shown as drawn, the
    // kind of file Quick Look shows; "" for the text, whose items say more.
    // Its label is for VoiceOver and the tooltip.
    QString m_info;
    QString m_infoLabel;
    bool m_modified = false;
    bool m_readOnly = false;
    bool m_inParts = false;   // read-only, the text's long lines cut in parts to show it (longLineCuts)
    bool m_canPreview = false;
    bool m_previewShown = true;
    bool m_wordWrap = false;
    bool m_wordWrapSet = false;   // given by QML: kept for every file shown
    bool m_lineNumbers = true;
    int m_pendingLine = 0;
    // As NSDocument's change count: the text is as saved while they match.
    int m_changeCount = 0;
    int m_savedCount = 0;
    bool m_infoPending = false;

    // The text as read: its encoding (an NSStringEncoding), whether it had a
    // byte order mark, and its line ending ("\n", "\r\n" or "\r").
    unsigned long m_encoding = 0;
    bool m_bom = false;
    QString m_lineEnding = QStringLiteral("\n");

    // The status bar's. The language was chosen in it, not found from the
    // file's name and text. The text's counts, of the text of generation
    // m_countedGeneration (-1 for none yet): characters and words are
    // counted off the main thread, m_countTimer after the last edit.
    bool m_languageChosen = false;
    bool m_indentSpaces = false;
    int m_indentWidth = 4;
    bool m_caretPending = false;
    QTimer *m_countTimer = nullptr;
    quint64 m_textGeneration = 0;
    quint64 m_countedGeneration = 0;
    qint64 m_characters = -1;
    qint64 m_words = -1;

    // The file on disk as last read or written: what a change there is told
    // from.
    DiskVersion m_disk;
    bool m_diskGone = false;     // nothing at the path, or another file (checkDisk)
    DiskVersion m_diskNoticed;   // the one the Changed notice is about
    // The one the editor's text was read from or saved as, or Keep Mine was
    // chosen for, which a save may write over, and the digest of the bytes
    // last read or saved. Not always m_disk: a preview loaded anew (load)
    // leaves the text behind it as it was.
    DiskVersion m_textDisk;
    QByteArray m_textDigest;
    void *m_watchSource = nullptr;   // dispatch_source_t, retained
    void *m_watchFolderSource = nullptr;   // the folder it is in: the same
    QElapsedTimer m_diskBurst;   // since the first of the events now settling
    QElapsedTimer m_textRead;    // since the text was last loaded
    QTimer *m_diskTimer = nullptr;
    Notice m_notice = Notice::None;
    quint64 m_noticeGeneration = 0;

    QString m_fontFamily;
    QString m_fontSource;
    qreal m_fontSize = 13;
    QTimer *m_zoomTimer = nullptr;   // a pinch's zoom, kept once it settles
    QColor m_textColor = QColor(QStringLiteral("#e6e6e6"));
    QColor m_backgroundColor = QColor(QStringLiteral("#1e1e1e"));
    // The colours chosen: for the groups (Settings > Editor), and for the
    // file shown ("" or invalid: its group's).
    QVariantMap m_groupThemes;
    QVariantMap m_groupBackgrounds;
    QVariantMap m_groupCustomBackgrounds;
    QString m_fileTheme;
    QString m_fileBackground;
    QColor m_fileCustomBackground;
    // What they come to (resolveColours): the text's colours, the
    // background's, each style's (a HighlightStyle), the selection's, the
    // caret's and the line numbers'.
    QColor m_editorText;
    QColor m_editorBackground;
    QList<QColor> m_styleColours;
    QColor m_selectionColour;
    QColor m_caretColour;
    QColor m_lineNumberColour;

    CRTFilePaneHost *m_host = nullptr;
    QList<QMetaObject::Connection> m_windowConnections;
    QList<QMetaObject::Connection> m_ancestorConnections;
    QVariantList m_optionGripAreas;
    QSizeF m_shownSize;
    qreal m_nativeOpacity = 1;
    qreal m_cornerRadius = 0;
    bool m_sidebarShown = true;
    bool m_explorerShown = false;
    bool m_explorerSyncPending = false;
    qreal m_explorerWidth = 220;
    QString m_explorerRoot;
    bool m_laidOut = false;
    bool m_keyboardSyncPending = false;
    bool m_highlightPending = false;
    bool m_tearingDown = false;

    // Frozen: the picture, which freeze it is of, and the freeze the last
    // frame drawn held (written on the render thread).
    bool m_frozen = false;
    QImage m_snapshot;
    bool m_snapshotDirty = false;
    quint64 m_freezeGeneration = 0;
    std::shared_ptr<std::atomic<quint64>> m_renderedGeneration;
};

/// For QML, as `filePanes`: what is asked before a file pane exists.
class FilePanes : public QObject
{
    Q_OBJECT
public:
    explicit FilePanes(QObject *parent = nullptr) : QObject(parent) {}
    /// The open panel, in folder `folder` when given: the file chosen,
    /// absolute, or "" for none.
    Q_INVOKABLE QString chooseFile(const QString &folder = QString());
    /// `path` (~ expanded) names a file, not a folder, that exists.
    Q_INVOKABLE bool isFile(const QString &path);
    /// Whether the person asked for less motion (System Settings >
    /// Accessibility > Display > Reduce Motion): what would fade or slide in
    /// QML then changes at once, as in the native views.
    Q_INVOKABLE bool reducesMotion() const;
    /// Settings > Editor: the kinds of file CRT Plus can be made the default
    /// app for, each { key, name, extensions, isDefault, partly, others,
    /// note }, as Launch Services has them now: the person can change them
    /// in Finder's Get Info at any time. `note`: what the box leaves out,
    /// or "".
    Q_INVOKABLE QVariantList defaultAppGroups();
    /// CRT Plus made the default app for the kind `key` names (`on`), or
    /// each of its types given back (`!on`) to the app it had: macOS asks
    /// the person about each type, one at a time (defaultAppAsking), then
    /// defaultAppChanged. One kind at a time: asked for another meanwhile,
    /// nothing is done.
    Q_INVOKABLE void setDefaultApp(const QString &key, bool on);
    /// setDefaultApp stopped once macOS has its answer for the type it asks
    /// about now: the types not asked about yet are left as they are.
    Q_INVOKABLE void cancelDefaultApp();
    /// The editor's colour themes, each { id, name }, "profile" first.
    Q_INVOKABLE QVariantList colourThemes();
    /// The groups of defaultAppGroups whose files take colours chosen in
    /// Settings > Editor (FilePaneView's groupThemes), each { key, name,
    /// extensions }; PDFs and pictures are not.
    Q_INVOKABLE QVariantList colourGroups();

signals:
    /// setDefaultApp is done: `message` says what changed, or, `failed`,
    /// what did not.
    void defaultAppChanged(const QString &key, const QString &message, bool failed);
    /// setDefaultApp asks macOS about the `index`th (from 1) of the `count`
    /// types of the kind `key` names that it changes.
    void defaultAppAsking(const QString &key, int index, int count);

private:
    struct DefaultAppRun;
    void askNextDefaultApp();
    void defaultAppAnswered(quint64 step, const QString &problem, bool timedOut);
    void defaultAppActivated();
    void finishDefaultApp();
    // The setDefaultApp running, or null; each question to macOS numbered,
    // so an answer that comes late is told from the next one's.
    std::shared_ptr<DefaultAppRun> m_defaultRun;
    quint64 m_defaultStep = 0;
};

#endif // FILEPANEVIEW_H
