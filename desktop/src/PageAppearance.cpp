// SPDX-License-Identifier: GPL-3.0-or-later
#include "PageAppearance.h"

#include <QImage>

#include <array>
#include <cmath>

namespace {

struct Rgb { float r, g, b; };

float toLinear(float v) { return v <= 0.04045f ? v / 12.92f : std::pow((v + 0.055f) / 1.055f, 2.4f); }
float toSrgb(float v) { return v <= 0.0031308f ? v * 12.92f : 1.055f * std::pow(v, 1.0f / 2.4f) - 0.055f; }

Rgb rgb255(int r, int g, int b) { return {r / 255.0f, g / 255.0f, b / 255.0f}; }
Rgb linear(Rgb c) { return {toLinear(c.r), toLinear(c.g), toLinear(c.b)}; }

struct Style {
    bool invert = false;
    Rgb ink;   // what black becomes (after the inversion, if any), as sRGB
    Rgb paper; // what white becomes
};

bool styleFor(const QString &name, Style *style)
{
    if (name == QLatin1String("dark"))
        *style = {true, {0.11f, 0.11f, 0.12f}, {0.88f, 0.88f, 0.88f}};
    else if (name == QLatin1String("night"))
        // Warm charcoal paper, soft cream text: about 12:1, less blue light.
        *style = {true, rgb255(0x1c, 0x1a, 0x17), rgb255(0xe6, 0xdc, 0xc8)};
    else if (name == QLatin1String("sepia"))
        *style = {false, {0.30f, 0.22f, 0.14f}, {0.96f, 0.91f, 0.80f}};
    else if (name == QLatin1String("solarizedLight"))
        // base3 paper; base02 text (base00 is too faint for small PDF type).
        *style = {false, rgb255(0x07, 0x36, 0x42), rgb255(0xfd, 0xf6, 0xe3)};
    else if (name == QLatin1String("solarizedDark"))
        // base03 paper; base2 text.
        *style = {true, rgb255(0x00, 0x2b, 0x36), rgb255(0xee, 0xe8, 0xd5)};
    else
        return false;
    return true;
}

const std::array<float, 256> &linearTable()
{
    static const std::array<float, 256> table = [] {
        std::array<float, 256> t{};
        for (int i = 0; i < 256; ++i)
            t[i] = toLinear(i / 255.0f);
        return t;
    }();
    return table;
}

constexpr int kSrgbSteps = 4096;
const std::array<uchar, kSrgbSteps + 1> &srgbTable()
{
    static const std::array<uchar, kSrgbSteps + 1> table = [] {
        std::array<uchar, kSrgbSteps + 1> t{};
        for (int i = 0; i <= kSrgbSteps; ++i)
            t[i] = uchar(std::lround(toSrgb(float(i) / kSrgbSteps) * 255.0f));
        return t;
    }();
    return table;
}

inline uchar encode(float v)
{
    v = v < 0 ? 0 : (v > 1 ? 1 : v);
    return srgbTable()[int(v * kSrgbSteps + 0.5f)];
}

} // namespace

void PageAppearance::apply(QImage &image, const QString &appearance)
{
    Style style;
    if (image.isNull() || !styleFor(appearance, &style))
        return;
    if (image.format() != QImage::Format_RGB888)
        image = image.convertToFormat(QImage::Format_RGB888);

    const Rgb ink = linear(style.ink);
    const Rgb paper = linear(style.paper);
    const Rgb span{paper.r - ink.r, paper.g - ink.g, paper.b - ink.b};
    const auto &lin = linearTable();

    for (int y = 0; y < image.height(); ++y) {
        uchar *p = image.scanLine(y);
        for (int x = 0; x < image.width(); ++x, p += 3) {
            float r = lin[p[0]], g = lin[p[1]], b = lin[p[2]];
            if (style.invert) {
                // Invert, then turn the hue half a turn in YIQ (negating I and Q): together
                // c' = 1 - 2·Y + c, which inverts grey and keeps hues.
                const float luma = 0.299f * r + 0.587f * g + 0.114f * b;
                const float shift = 1.0f - 2.0f * luma;
                // Not clamped until the end, like Core Image's float pipeline: saturated
                // colours keep more of their hue.
                r += shift;
                g += shift;
                b += shift;
            }
            p[0] = encode(ink.r + span.r * r);
            p[1] = encode(ink.g + span.g * g);
            p[2] = encode(ink.b + span.b * b);
        }
    }
}
