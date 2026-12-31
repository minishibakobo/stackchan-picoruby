#include <string.h>

#include "../include/live_chunk.h"

#define VERSION 1

static const uint8_t mark[] = {'L', 'C', VERSION};

static void
put(uint8_t *at, uint32_t value)
{
  for (int i = 0; i < 4; i++) at[i] = (uint8_t)(value >> 8 * i);
}

static uint32_t
get(const uint8_t *at)
{
  return at[0] | (uint32_t)at[1] << 8 | (uint32_t)at[2] << 16 | (uint32_t)at[3] << 24;
}

void
live_chunk_write(uint8_t *head, const live_chunk_t *chunk)
{
  memcpy(head, mark, sizeof mark);
  head[3] = chunk->kind;
  put(head + 4, chunk->number & LIVE_CHUNK_TOP);
  put(head + 8, chunk->time_ms & LIVE_CHUNK_TOP);
  put(head + 12, chunk->size);
}

bool
live_chunk_read(const uint8_t *head, live_chunk_t *chunk)
{
  if (memcmp(head, mark, sizeof mark) != 0) return false;
  *chunk = (live_chunk_t){.kind = head[3], .number = get(head + 4), .time_ms = get(head + 8), .size = get(head + 12)};
  return chunk->kind >= 1 && chunk->kind <= LIVE_CHUNK_KINDS && chunk->number <= LIVE_CHUNK_TOP && chunk->time_ms <= LIVE_CHUNK_TOP;
}

int32_t
live_chunk_apart(uint32_t later, uint32_t earlier)
{
  const uint32_t apart = (later - earlier) & LIVE_CHUNK_TOP;
  return apart > LIVE_CHUNK_TOP / 2 ? (int32_t)apart - (int32_t)LIVE_CHUNK_TOP - 1 : (int32_t)apart;
}

void
live_chunk_open(live_chunk_reader_t *reader, void *room, size_t bytes)
{
  *reader = (live_chunk_reader_t){.room = room, .longest = bytes - LIVE_CHUNK_HEAD_BYTES};
}

static bool
head_is_good(live_chunk_reader_t *reader)
{
  return live_chunk_read(reader->room, &reader->chunk) && reader->chunk.size <= reader->longest;
}

static void
find_the_next_head(live_chunk_reader_t *reader)
{
  do {
    reader->skipped++;
    reader->have--;
    memmove(reader->room, reader->room + 1, reader->have);
  } while (reader->have && memcmp(reader->room, mark, reader->have < sizeof mark ? reader->have : sizeof mark) != 0);
}

static bool
is_new(live_chunk_reader_t *reader)
{
  const int kind = reader->chunk.kind - 1;
  if (reader->begun[kind]) {
    const int32_t apart = live_chunk_apart(reader->chunk.number, reader->last[kind]);
    if (apart <= 0) {
      reader->late[kind]++;
      return false;
    }
    reader->missing[kind] += (uint32_t)apart - 1;
  }
  reader->begun[kind] = true;
  reader->last[kind] = reader->chunk.number;
  return true;
}

size_t
live_chunk_feed(live_chunk_reader_t *reader, const void *bytes, size_t count)
{
  const uint8_t *from = bytes;
  size_t used = 0;
  if (reader->whole) reader->have = 0;
  reader->whole = false;
  while (used < count) {
    const bool in_head = reader->have < LIVE_CHUNK_HEAD_BYTES;
    const size_t want = (in_head ? LIVE_CHUNK_HEAD_BYTES : LIVE_CHUNK_HEAD_BYTES + reader->chunk.size) - reader->have;
    const size_t take = want < count - used ? want : count - used;
    memcpy(reader->room + reader->have, from + used, take);
    reader->have += take;
    used += take;
    if (take < want) break;
    if (in_head && !head_is_good(reader)) {
      find_the_next_head(reader);
      continue;
    }
    if (reader->have < LIVE_CHUNK_HEAD_BYTES + reader->chunk.size) continue;
    if (is_new(reader)) {
      reader->whole = true;
      break;
    }
    reader->have = 0;
  }
  return used;
}

const uint8_t *
live_chunk_body(const live_chunk_reader_t *reader)
{
  return reader->room + LIVE_CHUNK_HEAD_BYTES;
}

#if defined(PICORB_VM_MRUBY)
#include "mruby/live_chunk.c"
#endif
