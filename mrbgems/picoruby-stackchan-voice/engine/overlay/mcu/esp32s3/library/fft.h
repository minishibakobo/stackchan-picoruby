#pragma once
#include <algorithm>
#include <cmath>
#include <utility>

static inline unsigned micros() { return 0; }
template <class T> static inline T constrain(T x, T lo, T hi) { return std::max(lo, std::min(x, hi)); }

static float turn[256][2];

static int dsps_fft2r_init_fc32(float *, int) {
  for (int i = 0; i < 256; i++) {
    const double angle = 3.14159265358979323846 * i / 256;
    turn[i][0] = float(std::cos(angle));
    turn[i][1] = float(-std::sin(angle));
  }
  return 0;
}

static void dsps_bit_rev_fc32(float *, int) {}

static void dsps_fft2r_fc32_aes3(float *x, int size) {
  for (int i = 1, j = 0; i < size; i++) {
    int b = size / 2;
    while (j & b) { j ^= b; b >>= 1; }
    j |= b;
    if (i < j) {
      std::swap(x[2 * i], x[2 * j]);
      std::swap(x[2 * i + 1], x[2 * j + 1]);
    }
  }
  for (int half = 1; half < size; half *= 2) {
    const int step = 256 / half;
    for (int block = 0; block < size; block += 2 * half) {
      float *p = x + 2 * block, *q = p + 2 * half;
      for (int j = 0; j < half; j++, p += 2, q += 2) {
        const float c = turn[j * step][0], s = turn[j * step][1];
        const float a = q[0] * c - q[1] * s, b = q[0] * s + q[1] * c;
        q[0] = p[0] - a;
        q[1] = p[1] - b;
        p[0] += a;
        p[1] += b;
      }
    }
  }
}
