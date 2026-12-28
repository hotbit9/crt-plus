#version 440

#ifndef CRT_RASTER_MODE
#define CRT_RASTER_MODE 0
#endif
#ifndef CRT_BURN_IN
#define CRT_BURN_IN 1
#endif
#ifndef CRT_DISPLAY_FRAME
#define CRT_DISPLAY_FRAME 1
#endif
#ifndef CRT_CHROMA
#define CRT_CHROMA 1
#endif

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 1) in float vBrightness;
layout(location = 2) in float vDistortionScale;
layout(location = 3) in float vDistortionFreq;
layout(location = 4) in float vNativeAnsi;

layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform ubuf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;
    vec4 fontColor;
    vec4 backgroundColor;
    vec2 virtualResolution;
    float rasterizationIntensity;
    float burnInLastUpdate;
    float burnInTime;
    float burnIn;
    float staticNoise;
    float screenCurvature;
    float glowingLine;
    float chromaColor;
    vec2 jitterDisplacement;
    float jitter;
    float horizontalSync;
    float horizontalSyncStrength;
    float flickering;
    vec2 scaleNoiseSize;
    float frameShininess;
    vec2 frameSize;          // per axis: utils.js frameSizePerAxis()
    float bloom;
    float preserveAnsiColors;
    vec2 marginFraction;
    vec4 profileFrameColor;
    float screenOpacity;     // TerminalWindow.terminalOpacity, via ShaderTerminal
    float ownColors;         // 1: what the picture holds with no alpha keeps its colors
};

layout(binding = 0) uniform sampler2D noiseSource;
layout(binding = 1) uniform sampler2D screenBuffer;
layout(binding = 2) uniform sampler2D burnInSource;
layout(binding = 3) uniform sampler2D frameSource;

float min2(vec2 v) { return min(v.x, v.y); }
float prod2(vec2 v) { return v.x * v.y; }
float sum2(vec2 v) { return v.x + v.y; }
float rgb2grey(vec3 v) { return dot(v, vec3(0.21, 0.72, 0.04)); }

vec2 distortCoordinates(vec2 coords){
    vec2 paddedCoords = coords * (vec2(1.0) + frameSize * 2.0) - frameSize;
    vec2 cc = (paddedCoords - vec2(0.5));
    float dist = dot(cc, cc) * screenCurvature;
    return (paddedCoords + cc * (1.0 + dist) * dist);
}

vec3 applyRasterization(vec2 screenCoords, vec3 texel, vec2 virtualRes, float intensity) {
#if CRT_RASTER_MODE == 0 || CRT_RASTER_MODE == 4
    return texel;
#else
    if (intensity <= 0.0) {
        return texel;
    }

    const float INTENSITY = 0.30;
    const float BRIGHTBOOST = 0.30;

#if CRT_RASTER_MODE == 1
    vec3 pixelHigh = ((1.0 + BRIGHTBOOST) - (0.2 * texel)) * texel;
    vec3 pixelLow  = ((1.0 - INTENSITY) + (0.1 * texel)) * texel;

    vec2 coords = fract(screenCoords * virtualRes) * 2.0 - vec2(1.0);
    float mask = 1.0 - abs(coords.y);

    vec3 rasterizationColor = mix(pixelLow, pixelHigh, mask);
    return mix(texel, rasterizationColor, intensity);
#elif CRT_RASTER_MODE == 2
    vec3 pixelHigh = ((1.0 + BRIGHTBOOST) - (0.2 * texel)) * texel;
    vec3 pixelLow  = ((1.0 - INTENSITY) + (0.1 * texel)) * texel;

    vec2 coords = fract(screenCoords * virtualRes) * 2.0 - vec2(1.0);
    coords = coords * coords;
    float mask = 1.0 - coords.x - coords.y;

    vec3 rasterizationColor = mix(pixelLow, pixelHigh, mask);
    return mix(texel, rasterizationColor, intensity);
#elif CRT_RASTER_MODE == 3
    const float SUBPIXELS = 3.0;
    vec3 offsets = vec3(3.141592654) * vec3(0.5, 0.5 - 2.0 / 3.0, 0.5 - 4.0 / 3.0);

    vec2 omega = vec2(3.141592654) * vec2(2.0) * virtualRes;
    vec2 angle = screenCoords * omega;
    vec3 xfactors = (SUBPIXELS + sin(angle.x + offsets)) / (SUBPIXELS + 1.0);

    vec3 result = texel * xfactors;
    vec3 pixelHigh = ((1.0 + BRIGHTBOOST) - (0.2 * result)) * result;
    vec3 pixelLow  = ((1.0 - INTENSITY) + (0.1 * result)) * result;

    vec2 coords = fract(screenCoords * virtualRes) * 2.0 - vec2(1.0);
    float mask = 1.0 - abs(coords.y);

    vec3 rasterizationColor = mix(pixelLow, pixelHigh, mask);
    return mix(texel, rasterizationColor, intensity);
#else
    return texel;
#endif
#endif
}

float randomPass(vec2 coords){
    return fract(smoothstep(-120.0, 0.0, coords.y - (virtualResolution.y + 120.0) * fract(time * 0.15)));
}

vec3 convertWithChroma(vec3 inColor) {
#if CRT_CHROMA == 1
    float grey = rgb2grey(inColor);
    float denom = max(grey, 0.0001);
    vec3 foregroundColor = mix(fontColor.rgb, inColor * fontColor.rgb / denom, chromaColor);
    return mix(backgroundColor.rgb, foregroundColor, grey);
#else
    return mix(backgroundColor.rgb, fontColor.rgb, rgb2grey(inColor));
#endif
}

void main() {
    float nativeAnsi = step(0.5, max(preserveAnsiColors, vNativeAnsi));
    vec2 cc = vec2(0.5) - qt_TexCoord0;
    float distance = length(cc);

    vec2 staticCoords = distortCoordinates(qt_TexCoord0);
    vec2 coords = qt_TexCoord0;

    float dst = sin((coords.y + time) * vDistortionFreq);
    coords.x += dst * vDistortionScale;

    vec4 noiseTexel = texture(noiseSource, scaleNoiseSize * coords + vec2(fract(time / 0.051), fract(time / 0.237)));

    vec2 txt_coords = coords + (noiseTexel.ba - vec2(0.5)) * jitterDisplacement * jitter;

    float color = 0.0001;
    color += noiseTexel.a * staticNoise * (1.0 - distance * 1.3);
    color += randomPass(coords * virtualResolution) * glowingLine;

#if CRT_DISPLAY_FRAME == 1
    vec4 frameColor = texture(frameSource, qt_TexCoord0);
    color *= (1.0 - frameColor.a);
#endif

    vec4 screenPixel = texture(screenBuffer, txt_coords);
    vec3 screenTexel = screenPixel.rgb;
    // A Chat View's diagram in color on a screen of one phosphor (OwnColors),
    // drawn as a native ANSI screen's pixels are.
    nativeAnsi = max(nativeAnsi, ownColors * (1.0 - screenPixel.a));
    vec3 txt_color = screenTexel;
    float bloomScale = 1.0 + max(bloom, 0.0);
    txt_color *= bloomScale;

#if CRT_BURN_IN == 1
    vec4 txt_blur = texture(burnInSource, staticCoords);
    float blurDecay = clamp((time - burnInLastUpdate) * burnInTime, 0.0, 1.0);
    vec3 burnInColor = 0.65 * (txt_blur.rgb - vec3(blurDecay)) * (1.0 - txt_blur.a);
    txt_color = max(txt_color, burnInColor);
#endif

    txt_color += vec3(color * (1.0 - nativeAnsi));
    txt_color = applyRasterization(staticCoords, txt_color, virtualResolution, rasterizationIntensity);

    vec3 finalColor = mix(convertWithChroma(txt_color), txt_color, nativeAnsi);
    float brightness = mix(1.0, vBrightness, step(0.0, flickering));
    finalColor *= brightness;

    // Settings > Terminal > Translucent when inactive: below 1 while another
    // app is the active one, how opaque the screen's background is drawn,
    // with the blurred desktop showing through the rest; the text, the
    // cursor, their glow and colored cells stay as they are. `cover` is the
    // share of the pixel that is not background: the light by which
    // convertWithChroma() mixes the background color and the font color,
    // relative to white's (white text covers the pixel),
    // or, for a screen in its own colors (native ANSI), whether the terminal
    // drew something other than the background color there. Only the
    // background's share is taken away: the color convertWithChroma() mixed
    // in, or, in its own colors, the pixel as drawn. `seeThrough` is the
    // share of the desktop the pixel lets through; the color is
    // premultiplied by what stays (drawn without blending into a window that
    // clears to transparent). At 1, nothing changes.
    float seeThrough = 0.0;
    if (screenOpacity < 1.0) {
        vec3 fromBackground = abs(screenTexel * bloomScale - backgroundColor.rgb);
        float cover = mix(clamp(rgb2grey(txt_color) / rgb2grey(vec3(1.0)), 0.0, 1.0),
                          smoothstep(0.0, 0.1, max(fromBackground.r, max(fromBackground.g, fromBackground.b))),
                          nativeAnsi);
        seeThrough = (1.0 - cover) * (1.0 - screenOpacity);
        finalColor -= mix(backgroundColor.rgb * brightness, finalColor, nativeAnsi) * seeThrough;
    }

    // The screen, in the frameSize-distorted coordinates the static shader
    // samples it in and TerminalFrame draws the frame round. Its rounded
    // corners count as in it: the profile's margin keeps the text out of
    // them, so the frame there lies over background, as see-through as
    // outside.
    float onScreen = step(0.0, staticCoords.x) * step(staticCoords.x, 1.0)
                   * step(0.0, staticCoords.y) * step(staticCoords.y, 1.0);

#if CRT_DISPLAY_FRAME == 1
    // Outside the screen frameSource is the frame, drawn as opaque as the
    // background, so that a flat frame in the background's color and the
    // screen read as one sheet. Inside it, it is the glass Ambient Light lays
    // over the screen (TerminalFrame), drawn as opaque as the pixel under it:
    // over the text as it is, over the background as see-through as that.
    float frameOpacity = mix(screenOpacity, 1.0 - seeThrough, onScreen);
    finalColor = mix(finalColor, frameColor.rgb * frameOpacity, frameColor.a);
    seeThrough = mix(seeThrough, 1.0 - frameOpacity, frameColor.a);
#endif

    // Margin band -> frame color. Moved OUTSIDE the CRT_DISPLAY_FRAME guard so it runs
    // even when the loaded shader variant is frame0 (frameEnabled false at runtime).
    // With preserveAnsiColors (nativeAnsi == 1) the
    // empty/black kterminalSource margin border bypasses convertWithChroma (which
    // would otherwise map black -> backgroundColor) and renders black. Repaint that
    // border with the frame color. The test runs in staticCoords -- the same
    // frameSize-distorted coordinates the static shader used to sample the screen --
    // so it lands on the real margin instead of the outer quad edge, and is limited
    // to the on-screen area (onScreen; the bezel is already composited above). Gated on
    // nativeAnsi so non-ANSI profiles keep their convertWithChroma margin.
    // marginFraction == 0 disables this for profiles without a margin.
    // Extend the band a hair past the margin boundary on its inner edge. The
    // screenBuffer's unpainted (black) FBO border bilinear-blends with the content
    // right at the seam, leaving a ~1px dark line exactly where the margin meets
    // the terminal; overlapping the content edge by ~2 virtual px paints over it.
    // seamGuard is 0 when there is no margin (marginFraction == 0) so margin-less
    // profiles get no band. For frameColor == backgroundColor (Cupertino default)
    // the overlap is imperceptible.
    vec2 seamGuard = step(vec2(0.0001), marginFraction) * (2.0 / max(virtualResolution, vec2(1.0)));
    float inBandX = step(staticCoords.x, marginFraction.x + seamGuard.x) + step(1.0 - marginFraction.x - seamGuard.x, staticCoords.x);
    float inBandY = step(staticCoords.y, marginFraction.y + seamGuard.y) + step(1.0 - marginFraction.y - seamGuard.y, staticCoords.y);
    float inMarginBand = clamp(inBandX + inBandY, 0.0, 1.0) * onScreen * nativeAnsi;
    // Fill the band with the profile's frame color, passed as an explicit uniform.
    // We can't sample it from frameSource here: TerminalFrame's flat path emits
    // alpha==0 in the screen interior and ShaderEffectSource colors are premultiplied,
    // so frameColor.rgb reads back black exactly where the margin is. profileFrameColor
    // is a straight (non-premultiplied) uniform = profileSettings.frameColor, so the
    // margin follows the (settable) Frame color and matches the bezel.
    // As translucent as the background, like the frame.
    finalColor = mix(finalColor, profileFrameColor.rgb * screenOpacity, inMarginBand);
    seeThrough = mix(seeThrough, 1.0 - screenOpacity, inMarginBand);

    // Premultiplied, as Qt Quick blends it: the item's opacity (a profile's
    // Opacity, TerminalContainer) scales the color with the alpha.
    fragColor = vec4(finalColor, 1.0 - seeThrough) * qt_Opacity;
}
