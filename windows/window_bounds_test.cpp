#include "runner/window_bounds.h"

#include <cassert>

int main() {
  const WindowBounds normal{120, 64, 900, 600};
  assert(normal.Valid());
  const auto left = normal.Fit(-1920, 40, 1920, 1040, 144);
  assert(left.x == -1740 && left.y == 136);
  assert(left.width == 1350 && left.height == 900);

  const auto small = normal.Fit(0, 0, 800, 550, 96);
  assert(small.x == 0 && small.y == 0);
  assert(small.width == 800 && small.height == 550);

  const auto moved = WindowBounds{2000, -90, 800, 500}.Fit(0, 0, 1280, 720, 120);
  assert(moved.x == 280 && moved.y == 0);
  assert(moved.width == 1000 && moved.height == 625);

  const auto tiny = WindowBounds{5, 5, 99, 99}.Fit(0, 0, 1280, 720, 0);
  assert(tiny.width == 320 && tiny.height == 300);
  assert((!WindowBounds{0, 0, 0, 0}.Valid()));
  assert((!WindowBounds{999999, 0, 800, 600}.Valid()));
}
