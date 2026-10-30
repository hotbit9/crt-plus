#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform ubuf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float screenCurvature;
    vec4 frameColor;
    vec2 frameSize;          // per axis: utils.js frameSizePerAxis()
    float screenRadius;
    vec2 viewportSize;
    float ambientLight;
    float frameShininess;
    float flatFrame;
};

float min2(vec2 v) { return min(v.x, v.y); }
float max2(vec2 v) { return max(v.x, v.y); }
float prod2(vec2 v) { return v.x * v.y; }
float rand2(vec2 v) { return fract(sin(dot(v, vec2(12.9898, 78.233))) * 43758.5453); }

vec2 distortCoordinates(vec2 coords){
    vec2 paddedCoords = coords * (vec2(1.0) + frameSize * 2.0) - frameSize;
    vec2 cc = (paddedCoords - vec2(0.5));
    float dist = dot(cc, cc) * screenCurvature;
    return (paddedCoords + cc * (1.0 + dist) * dist);
}

float roundedRectSdfPixels(vec2 p, vec2 topLeft, vec2 bottomRight, float radiusPixels, vec2 pixelScale) {
    vec2 sizePixels = (bottomRight - topLeft) * pixelScale;
    vec2 centerPixels = (topLeft + bottomRight) * 0.5 * pixelScale;
    vec2 localPixels = p * pixelScale - centerPixels;
    vec2 halfSize = sizePixels * 0.5 - vec2(radiusPixels);
    vec2 d = abs(localPixels) - halfSize;
    return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0) - radiusPixels;
}

void main() {
    vec2 staticCoords = qt_TexCoord0;
    vec2 coords = distortCoordinates(staticCoords);

    float screenRadiusPixels = screenRadius;
    float edgeSoftPixels = 1.0;

    // coords runs 0..1 across the screen on each axis, and frameSize differs per
    // axis. Scaling both axes by the shorter one's factor keeps the rounded corners
    // circles, with the radius they had. On a square terminal this is viewportSize.
    vec2 screenPixels = viewportSize * (1.0 + 2.0 * max2(frameSize)) / (vec2(1.0) + 2.0 * frameSize);

    // Bevel facets on the screen folded onto a square of its shorter side, so each
    // corner seam runs at 45 degrees from the screen corner to the frame corner.
    // On a square terminal facet is coords.
    vec2 pixels = coords * screenPixels;
    float side = min2(screenPixels);
    vec2 facet = (pixels - clamp(pixels - vec2(0.5 * side), vec2(0.0), screenPixels - vec2(side))) / side;
    float seamWidth = max(screenRadiusPixels, 0.5) / side;

    float e = min(
        smoothstep(-seamWidth, seamWidth, facet.x - facet.y),
        smoothstep(-seamWidth, seamWidth, facet.x - (1.0 - facet.y))
    );
    float s = min(
        smoothstep(-seamWidth, seamWidth, facet.y - facet.x),
        smoothstep(-seamWidth, seamWidth, facet.x - (1.0 - facet.y))
    );
    float w = min(
        smoothstep(-seamWidth, seamWidth, facet.y - facet.x),
        smoothstep(-seamWidth, seamWidth, (1.0 - facet.x) - facet.y)
    );
    float n = min(
        smoothstep(-seamWidth, seamWidth, facet.x - facet.y),
        smoothstep(-seamWidth, seamWidth, (1.0 - facet.x) - facet.y)
    );

    float distPixels = roundedRectSdfPixels(coords, vec2(0.0), vec2(1.0), screenRadiusPixels, screenPixels);

    float inScreen = smoothstep(0.0, edgeSoftPixels, -distPixels);

    // Flat frame: solid color without 3D bevel or inner border
    if (flatFrame > 0.5) {
        float alpha = mix(1.0, 0.0, inScreen);
        fragColor = vec4(frameColor.rgb, alpha) * qt_Opacity;
        return;
    }

    // Classic 3D bevel frame
    float frameShadow = (e * 0.66 + w * 0.66 + n * 0.33 + s);
    frameShadow *= smoothstep(0.0, edgeSoftPixels * 5.0, distPixels);

    float frameAlpha = 1.0 - frameShininess * 0.4;

    float alpha = mix(frameAlpha, mix(0.0, 0.3, ambientLight), inScreen);
    float glass = clamp(ambientLight * pow(prod2(coords * (1.0 - coords.yx)) * 25.0, 0.5) * inScreen, 0.0, 1.0);
    vec3 frameTint = frameColor.rgb * frameShadow;
    float noise = rand2(staticCoords * viewportSize) - 0.5;
    frameTint = clamp(frameTint + vec3(noise * 0.04), 0.0, 1.0);
    vec3 color = mix(frameTint, vec3(glass), inScreen);

    fragColor = vec4(color, alpha) * qt_Opacity;
}
