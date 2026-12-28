#version 440

// OwnColors.qml: a picture drawn over what it is of, with no alpha, which
// marks it for terminal_dynamic.frag as in colors of its own. Its edges,
// partly see-through, stay as they are drawn under it.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec4 texel = texture(source, qt_TexCoord0);
    if (texel.a < 0.999)
        discard;
    fragColor = vec4(texel.rgb, 0.0);
}
