/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
#include "sfsymbolprovider.h"

#import <Cocoa/Cocoa.h>
#include <QColor>
#include <QPixmap>
#include <QUrlQuery>

#include <cmath>

namespace {

// `v` on the half point, where a drawn glyph puts every line: at 2x it then
// covers whole pixels and stays sharp.
CGFloat snap(CGFloat v)
{
    return std::round(v * 2) / 2;
}

// "crtplus.dashboard", for the Dashboard: a box over two, joined as a tree,
// as the Dashboard draws who opened what. Drawn on an 18 by 16 grid, as high
// as SF Symbols' folder (0.84 of the point size), each line on the half point.
NSImage *dashboardGlyph(int pointSize, NSColor *color)
{
    const CGFloat unit = 0.84 * pointSize / 16;
    const CGFloat line = std::max<CGFloat>(1, snap(1.5 * unit));
    // By value: the drawing handler calls it once this has returned.
    const auto at = [unit](CGFloat v) { return snap(v * unit); };
    return [NSImage imageWithSize:NSMakeSize(at(18), at(16)) flipped:YES drawingHandler:^BOOL(NSRect) {
        [color set];
        NSBezierPath *tree = [NSBezierPath bezierPath];
        tree.lineWidth = line;
        tree.lineJoinStyle = NSLineJoinStyleRound;
        const CGFloat radius = at(1);
        [tree appendBezierPathWithRoundedRect:NSMakeRect(at(6.5), at(1), at(5), at(4)) xRadius:radius yRadius:radius];
        [tree appendBezierPathWithRoundedRect:NSMakeRect(at(1), at(11), at(5), at(4)) xRadius:radius yRadius:radius];
        [tree appendBezierPathWithRoundedRect:NSMakeRect(at(12), at(11), at(5), at(4)) xRadius:radius yRadius:radius];
        [tree moveToPoint:NSMakePoint(at(9), at(5))];
        [tree lineToPoint:NSMakePoint(at(9), at(8))];
        [tree moveToPoint:NSMakePoint(at(3.5), at(11))];
        [tree lineToPoint:NSMakePoint(at(3.5), at(8))];
        [tree lineToPoint:NSMakePoint(at(14.5), at(8))];
        [tree lineToPoint:NSMakePoint(at(14.5), at(11))];
        [tree stroke];
        return YES;
    }];
}

// A glyph SF Symbols lacks, drawn here in the way of its Regular weight at
// `pointSize`, in `color`; nil for any other name. "crtplus.dashboard" is
// dashboardGlyph's. "crtplus.floppydisk": a 3.5" diskette, for Save (SF
// Symbols has no floppy disk up to macOS 26): its body, the top right corner
// cut, the shutter with its window, and the label. As high as SF Symbols'
// folder is drawn (0.84 of the point size), its stroke as near that one's as
// keeps it whole pixels: every line on the half point (snap).
NSImage *drawnGlyph(const QString &name, int pointSize, NSColor *color)
{
    if (name == QLatin1String("crtplus.dashboard"))
        return dashboardGlyph(pointSize, color);
    if (name != QLatin1String("crtplus.floppydisk"))
        return nil;
    const CGFloat side = snap(0.84 * pointSize);
    const CGFloat line = std::max<CGFloat>(1, snap(0.075 * pointSize));
    const CGFloat near = line / 2, far = side - line / 2;
    const CGFloat radius = snap(0.11 * side), cut = snap(0.2 * side);
    const CGFloat shutterLeft = snap(0.27 * side), shutterRight = snap(0.69 * side);
    const CGFloat shutterBottom = snap(0.37 * side);
    const CGFloat labelLeft = snap(0.2 * side), labelRight = side - labelLeft, labelTop = snap(0.57 * side);
    return [NSImage imageWithSize:NSMakeSize(side, side) flipped:YES drawingHandler:^BOOL(NSRect) {
        [color set];
        NSBezierPath *body = [NSBezierPath bezierPath];
        body.lineWidth = line;
        body.lineJoinStyle = NSLineJoinStyleRound;
        [body moveToPoint:NSMakePoint(near + radius, near)];
        [body lineToPoint:NSMakePoint(far - cut, near)];
        [body lineToPoint:NSMakePoint(far, near + cut)];
        [body appendBezierPathWithArcFromPoint:NSMakePoint(far, far) toPoint:NSMakePoint(near, far) radius:radius];
        [body appendBezierPathWithArcFromPoint:NSMakePoint(near, far) toPoint:NSMakePoint(near, near) radius:radius];
        [body appendBezierPathWithArcFromPoint:NSMakePoint(near, near) toPoint:NSMakePoint(far, near) radius:radius];
        [body closePath];
        // The shutter and the label, open where they meet the body's edge.
        [body moveToPoint:NSMakePoint(shutterLeft, near)];
        [body lineToPoint:NSMakePoint(shutterLeft, shutterBottom)];
        [body lineToPoint:NSMakePoint(shutterRight, shutterBottom)];
        [body lineToPoint:NSMakePoint(shutterRight, near)];
        [body moveToPoint:NSMakePoint(labelLeft, far)];
        [body lineToPoint:NSMakePoint(labelLeft, labelTop)];
        [body lineToPoint:NSMakePoint(labelRight, labelTop)];
        [body lineToPoint:NSMakePoint(labelRight, far)];
        [body stroke];
        // The shutter's window, at its right.
        const CGFloat windowRight = shutterRight - line / 2 - line;
        [[NSBezierPath bezierPathWithRect:NSMakeRect(windowRight - 1.5 * line, near + line, 1.5 * line,
                                                     shutterBottom - near - 2.5 * line)] fill];
        return YES;
    }];
}

} // namespace

SFSymbolProvider::SFSymbolProvider()
    : QQuickImageProvider(QQuickImageProvider::Pixmap)
{
}

QPixmap SFSymbolProvider::requestPixmap(const QString &id, QSize *size, const QSize &requestedSize)
{
    // Parse "symbolName?size=16&dark=1&mono=1&color=rrggbb"
    QString symbolName = id;
    int pointSize = 16;
    bool dark = false;
    bool mono = false;
    // Mono only: the glyph's colour, as hex digits (rrggbb or aarrggbb)
    // without the #, in place of the grey `dark` picks.
    QColor monoTint;

    int queryIdx = id.indexOf('?');
    if (queryIdx != -1) {
        symbolName = id.left(queryIdx);
        QUrlQuery query(id.mid(queryIdx + 1));
        if (query.hasQueryItem("size"))
            pointSize = query.queryItemValue("size").toInt();
        if (query.hasQueryItem("dark"))
            dark = query.queryItemValue("dark").toInt() != 0;
        if (query.hasQueryItem("mono"))
            mono = query.queryItemValue("mono").toInt() != 0;
        if (query.hasQueryItem("color"))
            monoTint = QColor::fromString(QLatin1Char('#') + query.queryItemValue("color"));
    }

    // Only use requestedSize if no explicit size was given in the URL
    if (queryIdx == -1 && requestedSize.width() > 0)
        pointSize = requestedSize.width();

    @autoreleasepool {
        NSColor *monoColor = monoTint.isValid()
            ? [NSColor colorWithSRGBRed:monoTint.redF() green:monoTint.greenF()
                                   blue:monoTint.blueF() alpha:monoTint.alphaF()]
            : dark
            ? [NSColor colorWithWhite:0.75 alpha:1.0]
            : [NSColor colorWithWhite:0.35 alpha:1.0];
        // One of the app's own glyphs is in the mono colour, palette or not.
        NSImage *symbol = drawnGlyph(symbolName, pointSize, monoColor);
        const bool drawn = symbol != nil;
        if (!drawn)
            symbol = [NSImage imageWithSystemSymbolName:symbolName.toNSString()
                               accessibilityDescription:nil];
        if (!symbol) {
            if (size) *size = QSize(pointSize, pointSize);
            return QPixmap(pointSize, pointSize);
        }

        // Set appearance so palette rendering matches the current theme
        NSAppearance *savedAppearance = [NSAppearance currentAppearance];
        NSAppearance *targetAppearance = [NSAppearance appearanceNamed:
            dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
        [NSAppearance setCurrentAppearance:targetAppearance];

        // Symbol rendering configuration
        NSImageSymbolConfiguration *config =
            [NSImageSymbolConfiguration configurationWithPointSize:pointSize
                                                            weight:NSFontWeightRegular
                                                             scale:NSImageSymbolScaleMedium];

        // "mono" for hierarchical single-color, default is palette (bell badge)
        if (mono) {
            config = [config configurationByApplyingConfiguration:
                [NSImageSymbolConfiguration configurationWithHierarchicalColor:monoColor]];
        } else {
            NSColor *bellColor = dark
                ? [NSColor colorWithWhite:0.9 alpha:1.0]
                : [NSColor colorWithWhite:0.45 alpha:1.0];
            config = [config configurationByApplyingConfiguration:
                [NSImageSymbolConfiguration configurationWithPaletteColors:
                    @[[NSColor systemRedColor], bellColor]]];
        }
        if (!drawn)
            symbol = [symbol imageWithSymbolConfiguration:config];

        NSSize imgSize = symbol.size;
        CGFloat scale = 2.0;  // Always render at 2x for Retina crispness

        // Render at 2x, set devicePixelRatio so QML displays at logical size.
        // Mono: scale glyph to fit pointSize height, tight canvas, then crop
        // to content bounds (removes SF Symbol built-in alignment margins).
        // Palette: use glyph's natural size (bell badge etc.).
        int canvasW, canvasH;
        CGFloat drawX = 0, drawY = 0;
        CGFloat drawW = imgSize.width, drawH = imgSize.height;
        if (mono) {
            if (imgSize.height > pointSize) {
                CGFloat fitScale = (CGFloat)pointSize / imgSize.height;
                drawW = imgSize.width * fitScale;
                drawH = pointSize;
            }
            canvasW = (int)ceil(drawW * scale);
            canvasH = (int)ceil(drawH * scale);
        } else {
            canvasW = (int)ceil(imgSize.width * scale);
            canvasH = (int)ceil(imgSize.height * scale);
        }

        if (canvasW <= 0 || canvasH <= 0) {
            [NSAppearance setCurrentAppearance:savedAppearance];
            if (size) *size = QSize(pointSize, pointSize);
            return QPixmap(pointSize, pointSize);
        }

        // Draw into a CGBitmapContext (flipped for top-left origin)
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(NULL, canvasW, canvasH, 8, canvasW * 4,
            cs, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(cs);
        if (!ctx) {
            [NSAppearance setCurrentAppearance:savedAppearance];
            if (size) *size = QSize(pointSize, pointSize);
            return QPixmap(pointSize, pointSize);
        }

        // NSGraphicsContext from CGContext for NSImage drawing
        NSGraphicsContext *nsCtx = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:YES];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:nsCtx];

        NSAffineTransform *xform = [NSAffineTransform transform];
        [xform scaleXBy:scale yBy:scale];
        [xform concat];

        [symbol drawInRect:NSMakeRect(drawX, drawY, drawW, drawH)
                  fromRect:NSZeroRect
                 operation:NSCompositingOperationSourceOver
                  fraction:1.0];

        [NSGraphicsContext restoreGraphicsState];
        [NSAppearance setCurrentAppearance:savedAppearance];

        CGImageRef cgImage = CGBitmapContextCreateImage(ctx);
        CGContextRelease(ctx);

        QImage qImage(canvasW, canvasH, QImage::Format_RGBA8888_Premultiplied);
        qImage.fill(Qt::transparent);

        CGColorSpaceRef cs2 = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef drawCtx = CGBitmapContextCreate(
            qImage.bits(), canvasW, canvasH, 8, qImage.bytesPerLine(),
            cs2, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrderDefault);
        CGColorSpaceRelease(cs2);

        if (drawCtx) {
            CGContextDrawImage(drawCtx, CGRectMake(0, 0, canvasW, canvasH), cgImage);
            CGContextRelease(drawCtx);
        }
        CGImageRelease(cgImage);

        // For mono mode, crop to content bounding box to remove
        // SF Symbol's built-in alignment margins
        if (mono) {
            int minX = canvasW, minY = canvasH, maxX = 0, maxY = 0;
            for (int y = 0; y < canvasH; ++y) {
                const uchar *row = qImage.constScanLine(y);
                for (int x = 0; x < canvasW; ++x) {
                    if (row[x * 4 + 3] > 0) { // alpha > 0
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                        if (y < minY) minY = y;
                        if (y > maxY) maxY = y;
                    }
                }
            }
            if (maxX >= minX && maxY >= minY) {
                qImage = qImage.copy(minX, minY, maxX - minX + 1, maxY - minY + 1);
            }
        }

        QPixmap pixmap = QPixmap::fromImage(qImage);
        pixmap.setDevicePixelRatio(scale);

        QSize logicalSize(qRound(qImage.width() / scale),
                          qRound(qImage.height() / scale));
        if (size) *size = logicalSize;
        return pixmap;
    }
}
