#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../../mrbgems/picoruby-stackchan-sound/include/stackchan_duplex.h"

#define BLOCK  STACKCHAN_DUPLEX_BLOCK_FRAMES
#define BLOCKS STACKCHAN_DUPLEX_DMA_BLOCKS
#define LINE   (1 << 16)
#define CHUNK  1536

static stackchan_duplex_t duplex;
static int16_t play_ring[STACKCHAN_DUPLEX_RING_SAMPLES];
static int16_t ref_ring[STACKCHAN_DUPLEX_RING_SAMPLES];
static int16_t mic_ring[STACKCHAN_DUPLEX_RING_SAMPLES];
static int16_t tx[BLOCKS][BLOCK * 2];
static int16_t rx[BLOCK * 2];
static int16_t line[LINE];
static uint32_t block, delay, noise = 0x1234567u;
static int slot, feeding, ear_on = 1, miss_tx, miss_rx;
static uint32_t late_tx = 1, late_rx = 1;
static FILE *ear_file, *dout_file;

static int16_t
next_noise(void)
{
  noise ^= noise << 13;
  noise ^= noise >> 17;
  noise ^= noise << 5;
  const int16_t sample = (int16_t)(noise % 16001u) - 8000;
  return sample ? sample : 1;
}

static void
feed(void)
{
  int16_t samples[BLOCK];
  while (stackchan_duplex_room(&duplex) >= BLOCK) {
    for (int i = 0; i < BLOCK; i++) samples[i] = next_noise();
    if (stackchan_duplex_write(&duplex, samples, BLOCK) != BLOCK) exit(3);
  }
}

static void
sound(int count, int value)
{
  int16_t samples[BLOCK];
  for (int i = 0; i < BLOCK; i++) samples[i] = (int16_t)value;
  int accepted = 0;
  while (count) {
    const int n = count < BLOCK ? count : BLOCK;
    const int took = (int)stackchan_duplex_write(&duplex, samples, n);
    accepted += took;
    if (took < n) break;
    count -= n;
  }
  printf("accepted=%d\n", accepted);
}

static void
listen(void)
{
  static int16_t mic[CHUNK], ref[CHUNK];
  while (stackchan_duplex_read(&duplex, mic, ref, CHUNK)) {
    const int32_t header[2] = { (int32_t)(duplex.ear_at - CHUNK), CHUNK };
    fwrite(header, sizeof header, 1, ear_file);
    fwrite(mic, 2, CHUNK, ear_file);
    fwrite(ref, 2, CHUNK, ear_file);
  }
}

static void
step(void)
{
  if (feeding) feed();
  int16_t *playing = tx[block % BLOCKS];
  for (int i = 0; i < BLOCK; i++) {
    const uint32_t at = block * BLOCK + i;
    if (playing[2 * i] != playing[2 * i + 1]) exit(4);
    line[at % LINE] = playing[2 * i];
    fwrite(&playing[2 * i], 2, 1, dout_file);
  }
  for (int i = 0; i < BLOCK; i++) {
    const uint32_t at = block * BLOCK + i;
    rx[2 * i + slot] = line[(at - delay) % LINE];
    rx[2 * i + 1 - slot] = 12345;
  }
  if (miss_tx) {
    miss_tx--;
    late_tx++;
  } else {
    stackchan_duplex_on_sent(&duplex, playing, late_tx);
    late_tx = 1;
  }
  if (miss_rx) {
    miss_rx--;
    late_rx++;
  } else {
    stackchan_duplex_on_recv(&duplex, rx, late_rx);
    late_rx = 1;
  }
  block++;
  if (ear_on) listen();
}

static void
start_at(uint32_t blocks)
{
  const uint32_t frames = blocks * BLOCK;
  duplex.sent = duplex.received = duplex.busy_until = blocks;
  duplex.ref_claim = duplex.ref_head = frames + BLOCKS * BLOCK;
  duplex.mic_claim = duplex.mic_head = duplex.ear_at = frames;
  duplex.play_written = duplex.play_read = duplex.end_at = duplex.flush_to = frames;
}

static void
status(void)
{
  stackchan_duplex_counts_t counts;
  stackchan_duplex_counts(&duplex, &counts);
  printf("block=%u skip=%u resync=%u starved=%u ear_drop=%u drained=%d level=%d room=%u\n", block, counts.skip, counts.resync,
         counts.starved, counts.ear_drop, stackchan_duplex_drained(&duplex), stackchan_duplex_level(&duplex),
         (unsigned)stackchan_duplex_room(&duplex));
}

static int stress_blocks, stress_done;

static void *
stress_line(void *unused)
{
  (void)unused;
  for (int i = 0; i < stress_blocks; i++) step();
  __atomic_store_n(&stress_done, 1, __ATOMIC_RELEASE);
  return NULL;
}

static void
stress(int blocks)
{
  pthread_t thread;
  ear_on = 0;
  feeding = 1;
  stress_blocks = blocks;
  if (pthread_create(&thread, NULL, stress_line, NULL)) exit(5);
  int chunks = 0;
  while (!__atomic_load_n(&stress_done, __ATOMIC_ACQUIRE)) {
    static int16_t mic[CHUNK], ref[CHUNK];
    if (!stackchan_duplex_read(&duplex, mic, ref, CHUNK)) continue;
    const int32_t header[2] = { (int32_t)(duplex.ear_at - CHUNK), CHUNK };
    fwrite(header, sizeof header, 1, ear_file);
    fwrite(mic, 2, CHUNK, ear_file);
    fwrite(ref, 2, CHUNK, ear_file);
    chunks++;
  }
  pthread_join(thread, NULL);
  printf("chunks=%d\n", chunks);
}

static int
weight(int kind)
{
  static stackchan_resampler_t resampler;
  stackchan_resample_init(&resampler, (stackchan_resample_kind_t)kind);
  long most = 0;
  for (int phase = 0; phase < resampler.up; phase++) {
    long sum = 0;
    for (int tap = 0; tap < resampler.count; tap++) sum += labs(resampler.taps[phase * resampler.count + tap]);
    if (sum > most) most = sum;
  }
  printf("%ld\n", most);
  return 0;
}

static int
resample(int kind, int most)
{
  static stackchan_resampler_t resampler;
  static int16_t in[1024], out[1024 * 6];
  stackchan_resample_init(&resampler, (stackchan_resample_kind_t)kind);
  int size = 1;
  for (;;) {
    const size_t n = fread(in, 2, size, stdin);
    if (!n) return 0;
    fwrite(out, 2, stackchan_resample(&resampler, in, n, out), stdout);
    size = size % most + 1;
  }
}

int
main(int argc, char **argv)
{
  if (argc == 4 && !strcmp(argv[1], "resample")) return resample(atoi(argv[2]), atoi(argv[3]));
  if (argc == 3 && !strcmp(argv[1], "weight")) return weight(atoi(argv[2]));
  if (argc != 5) return 2;
  delay = (uint32_t)atoi(argv[1]);
  slot = atoi(argv[2]);
  ear_file = fopen(argv[3], "wb");
  dout_file = fopen(argv[4], "wb");
  if (!ear_file || !dout_file) return 2;
  memset(ref_ring, 0x55, sizeof ref_ring);
  memset(mic_ring, 0x55, sizeof mic_ring);
  stackchan_duplex_init(&duplex, play_ring, ref_ring, mic_ring, slot);

  char command[32], word[32];
  while (scanf("%31s", command) == 1) {
    int a = 0, b = 0;
    if (!strcmp(command, "run")) {
      if (scanf("%d", &a) != 1) return 2;
      while (a--) step();
    } else if (!strcmp(command, "miss")) {
      if (scanf("%31s %d", word, &a) != 2) return 2;
      if (strcmp(word, "rx")) miss_tx = a;
      if (strcmp(word, "tx")) miss_rx = a;
    } else if (!strcmp(command, "feed")) {
      if (scanf("%d", &feeding) != 1) return 2;
    } else if (!strcmp(command, "ear")) {
      if (scanf("%d", &ear_on) != 1) return 2;
    } else if (!strcmp(command, "sound")) {
      if (scanf("%d %d", &a, &b) != 2) return 2;
      sound(a, b);
    } else if (!strcmp(command, "end")) {
      stackchan_duplex_end(&duplex);
    } else if (!strcmp(command, "flush")) {
      stackchan_duplex_flush(&duplex);
    } else if (!strcmp(command, "gain")) {
      if (scanf("%d", &a) != 1) return 2;
      stackchan_duplex_set_gain(&duplex, a);
    } else if (!strcmp(command, "start_at")) {
      if (scanf("%d", &a) != 1) return 2;
      start_at((uint32_t)a);
      block = 0;
    } else if (!strcmp(command, "stress")) {
      if (scanf("%d", &a) != 1) return 2;
      stress(a);
    } else if (!strcmp(command, "status")) {
      status();
    } else {
      return 2;
    }
  }
  return fclose(ear_file) || fclose(dout_file) ? 1 : 0;
}
