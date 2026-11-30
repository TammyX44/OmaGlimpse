#version 440
// Liquid-glass card. Constants and the SDF / smoothstep / normal match
// lib/LiquidGlass.js. Strength, tint and highlight colours arrive as uniforms
// from that file and from GlassTokens; nothing here picks a theme colour.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cardWidth;
    float cardHeight;
    float radius;
    float originX;
    float originY;
    float screenWidth;
    float screenHeight;
    float band;
    float depth;
    float chroma;
    float satBoost;
    float highlight;
    float specularGain;
    float lightTheme;
    float contourAlpha;
    float topSheen;
    float bottomShade;
    vec4 tint;
    vec4 rimColor;
    vec4 counterColor;
    vec4 inkColor;
};

layout(binding = 1) uniform sampler2D backdrop;

#define LIGHT_X -0.55
#define LIGHT_Y -0.83
#define COUNTER_X 0.48
#define COUNTER_Y 0.88
#define RIM_PX 1.8
#define CONTOUR_INNER 1.1
#define CONTOUR_OUTER 3.3
#define COUNTER_SCALE 0.55
#define LIGHT_LIFT 0.055
#define LIGHT_COOL_MIX 0.30
#define LIGHT_SAT_SCALE 0.35
#define LIGHT_LIFT_RIM 0.45

float roundedRectSdf(vec2 p, vec2 size, float r) {
    vec2 q = abs(p - size * 0.5) - (size * 0.5 - vec2(r));
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

float smooth01(float t) {
    float x = clamp(t, 0.0, 1.0);
    return x * x * (3.0 - 2.0 * x);
}

vec3 sampleBackdrop(vec2 screenPx) {
    vec2 uv = screenPx / vec2(max(screenWidth, 1.0), max(screenHeight, 1.0));
    uv = clamp(uv, vec2(0.001), vec2(0.999));
    return texture(backdrop, uv).rgb;
}

void main() {
    vec2 size = vec2(max(cardWidth, 1.0), max(cardHeight, 1.0));
    vec2 p = qt_TexCoord0 * size;
    float r = min(radius, min(size.x, size.y) * 0.5);
    float sd = roundedRectSdf(p, size, r);
    if (sd > 1.0) {
        fragColor = vec4(0.0);
        return;
    }

    float gx = roundedRectSdf(p + vec2(1.0, 0.0), size, r) - roundedRectSdf(p - vec2(1.0, 0.0), size, r);
    float gy = roundedRectSdf(p + vec2(0.0, 1.0), size, r) - roundedRectSdf(p - vec2(0.0, 1.0), size, r);
    float glen = length(vec2(gx, gy));
    vec2 outward = glen > 1e-4 ? vec2(gx, gy) / glen : vec2(0.0);
    vec2 inward = -outward;
    float dist = sd < 0.0 ? -sd : 0.0;
    float weight = (sd <= 0.0 && band > 0.0 && dist > 0.0 && dist < band)
        ? (1.0 - smooth01(dist / band)) : 0.0;

    vec2 screenP = vec2(originX, originY) + p;
    vec2 sampleP = screenP + inward * (depth * weight);
    vec3 rgb;
    vec3 center = vec3(0.0);
    if (weight > 0.04) {
        vec2 dir = inward;
        float c = chroma * weight;
        rgb = vec3(
            sampleBackdrop(sampleP + dir * c).r,
            sampleBackdrop(sampleP).g,
            sampleBackdrop(sampleP - dir * c).b);
    } else {
        // A little interior blur. One shader pass, no extra layer.
        vec2 a = vec2(1.5, 0.0);
        vec2 b = vec2(0.0, 1.5);
        center = sampleBackdrop(screenP);
        rgb = center * 0.42
            + (sampleBackdrop(screenP + a) + sampleBackdrop(screenP - a)
             + sampleBackdrop(screenP + b) + sampleBackdrop(screenP - b)) * 0.145;
    }

    float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    float y = clamp(p.y / size.y, 0.0, 1.0);
    if (lightTheme < 0.5) {
        // Dark Liquid. Unchanged from the previous shader.
        rgb = mix(vec3(luma), rgb, 1.0 + satBoost);
        float tintA = tint.a * (1.0 - 0.72 * weight);
        rgb = mix(rgb, tint.rgb, clamp(tintA, 0.0, 1.0));
        rgb += vec3(topSheen * (1.0 - smooth01(y / 0.45)));
        rgb *= 1.0 - bottomShade * smooth01((y - 0.62) / 0.38);
    } else {
        // Light Liquid: a small cool-white lift of the wallpaper. Additive, so
        // the interior is never darker than the backdrop. The theme colour
        // only tints that lift; it is not laid on as a grey veil.
        rgb = mix(vec3(luma), rgb, 1.0 + satBoost * LIGHT_SAT_SCALE);
        vec3 liftColor = mix(vec3(1.0), tint.rgb, LIGHT_COOL_MIX);
        float lift = LIGHT_LIFT * (1.0 - LIGHT_LIFT_RIM * weight);
        rgb += liftColor * lift;
        // Blur may pull a pixel under the wallpaper at a dark edge. The bend
        // stays; only the calm interior is held up to the paper under it.
        if (weight <= 0.04) rgb = max(rgb, center);
        rgb += vec3(topSheen * 0.35 * (1.0 - smooth01(y / 0.32)));
    }

    vec2 lightDir = normalize(vec2(LIGHT_X, LIGHT_Y));
    vec2 counterDir = normalize(vec2(COUNTER_X, COUNTER_Y));
    float fres = dist > 0.0 ? pow(clamp(1.0 - dist / RIM_PX, 0.0, 1.0), 2.0) : 0.0;
    float facing = pow(max(dot(outward, lightDir), 0.0), 2.0);
    float counterFacing = pow(max(dot(outward, counterDir), 0.0), 2.0);
    float spec = fres * (0.25 + 0.75 * facing) * highlight;
    float counter = fres * counterFacing * highlight * COUNTER_SCALE;
    rgb += rimColor.rgb * spec * rimColor.a * specularGain;
    rgb += counterColor.rgb * counter * counterColor.a * specularGain;
    float contourU = clamp((dist - CONTOUR_INNER) / (CONTOUR_OUTER - CONTOUR_INNER), 0.0, 1.0);
    float contour = (dist > CONTOUR_INNER && dist < CONTOUR_OUTER) ? sin(contourU * 3.14159265) : 0.0;
    rgb += rimColor.rgb * contour * contourAlpha * highlight;

    float hair = (1.0 - smoothstep(0.0, 1.25, dist)) * lightTheme;
    rgb = mix(rgb, inkColor.rgb, clamp(hair * inkColor.a, 0.0, 1.0));

    float aa = 1.0 - smoothstep(0.0, 1.0, sd);
    // qt_Matrix stays live so the uniform block is not stripped.
    aa *= 1.0 + qt_Matrix[3][3] * 0.0;
    fragColor = vec4(clamp(rgb, 0.0, 1.0) * aa, aa) * qt_Opacity;
}
