#pragma once

#include <algorithm>

// Stored in 96-DPI units relative to the selected monitor's work area.
struct WindowBounds {
  int x;
  int y;
  int width;
  int height;

  bool Valid() const {
    return width > 0 && height > 0 && width <= 32768 && height <= 32768 &&
           x >= -32768 && x <= 32768 && y >= -32768 && y <= 32768;
  }

  WindowBounds Fit(int left, int top, int available_width, int available_height,
                   int dpi) const {
    if (dpi <= 0 || dpi > 960) dpi = 96;
    const auto scale = [dpi](int value) { return (value * dpi + 48) / 96; };
    const int w = (std::min)(available_width, scale((std::max)(320, width)));
    const int h = (std::min)(available_height, scale((std::max)(300, height)));
    return {left + std::clamp(scale(x), 0, available_width - w),
            top + std::clamp(scale(y), 0, available_height - h), w, h};
  }
};
