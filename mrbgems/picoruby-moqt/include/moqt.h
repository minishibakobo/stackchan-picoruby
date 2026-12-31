#ifndef MOQT_H
#define MOQT_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define MOQT_VI64_BYTES   9
#define MOQT_SPACE_FIELDS 32

enum {
  MOQT_REQUEST_ERROR = 0x05,
  MOQT_REQUEST_OK    = 0x07,
  MOQT_PUBLISH_DONE  = 0x0B,
  MOQT_PUBLISH       = 0x1D,
  MOQT_SETUP         = 0x2F00,
};

enum {
  MOQT_SHORT                   = -1,
  MOQT_TOO_LARGE               = -2,
  MOQT_NOT_DONE_HERE           = -3,
  MOQT_NO_ERROR                = 0x0,
  MOQT_MALFORMED_KEY_VALUE     = 0x6,
  MOQT_INVALID_STREAM_HEADER   = 0x200,
  MOQT_MALFORMED_OBJECT        = 0x201,
  MOQT_INVALID_OBJECT_STATUS   = 0x202,
  MOQT_TRUNCATED_OBJECT        = 0x203,
  MOQT_MALFORMED_MESSAGE       = 0x300,
  MOQT_INVALID_FIELD           = 0x301,
  MOQT_INVALID_TRACK_NAMESPACE = 0x302,
  MOQT_UNEXPECTED_MESSAGE      = 0x303,
  MOQT_INVALID_PARAMETER       = 0x305,
  MOQT_CLOSED_CONTROL_STREAM   = 0x306,
  MOQT_DELTA_ENCODING_OVERFLOW = 0x400,
  MOQT_FIELD_LENGTH_EXCEEDED   = 0x401,
};

enum {
  MOQT_NORMAL       = 0x0,
  MOQT_END_OF_GROUP = 0x3,
  MOQT_END_OF_TRACK = 0x4,
};

enum {
  MOQT_SETUP_IMPLEMENTATION             = 0x07,
  MOQT_PROPERTY_TIMESCALE               = 0x08,
  MOQT_PROPERTY_DEFAULT_PRIORITY        = 0x0E,
  MOQT_PROPERTY_TIMESTAMP               = 0x10,
  MOQT_PROPERTY_DEFAULT_GROUP_ORDER     = 0x22,
  MOQT_ASCENDING                        = 1,
  MOQT_DESCENDING                       = 2,
  MOQT_INTERNAL_ERROR                   = 0x0,
  MOQT_TRACK_ENDED                      = 0x2,
  MOQT_CANCELLED                        = 0x1,
};

typedef struct {
  const uint8_t *bytes;
  size_t size;
} moqt_text_t;

typedef struct {
  uint64_t request, track;
  moqt_text_t space[MOQT_SPACE_FIELDS], name;
  int space_fields;
  bool has_largest;
  uint64_t largest_group, largest_object;
  uint64_t timescale, priority, group_order, unknown_mandatory;
} moqt_publish_t;

typedef struct {
  uint64_t code, count;
  moqt_text_t reason;
} moqt_end_t;

typedef struct {
  uint64_t track, group, subgroup, object, timestamp, timescale, status, size;
  uint8_t priority;
  bool has_priority, has_timestamp, has_timescale, first_object, end_of_group;
} moqt_object_t;

typedef struct {
  uint8_t *room;
  size_t longest, have, head;
  uint64_t type, size;
  bool whole;
} moqt_control_t;

typedef struct {
  uint8_t *room;
  size_t longest, have, head;
  moqt_object_t object;
  uint8_t flags;
  bool begun, first_read, ended, whole;
} moqt_subgroup_t;

#ifdef __cplusplus
extern "C" {
#endif
size_t moqt_write_vi64(uint8_t *to, uint64_t value);
int moqt_read_vi64(const uint8_t **at, const uint8_t *end, uint64_t *value);

size_t moqt_write_setup(uint8_t *to, size_t room, moqt_text_t implementation);
size_t moqt_write_publish(uint8_t *to, size_t room, const moqt_publish_t *publish);
size_t moqt_write_request_ok(uint8_t *to, size_t room);
size_t moqt_write_request_error(uint8_t *to, size_t room, const moqt_end_t *error);
size_t moqt_write_publish_done(uint8_t *to, size_t room, const moqt_end_t *done);
size_t moqt_write_datagram_head(uint8_t *to, size_t room, const moqt_object_t *object);
size_t moqt_write_subgroup_head(uint8_t *to, size_t room, const moqt_object_t *object);
size_t moqt_write_object_head(uint8_t *to, size_t room, const moqt_object_t *object, uint64_t delta);

void moqt_control_open(moqt_control_t *control, void *room, size_t bytes);
int moqt_control_feed(moqt_control_t *control, const void *bytes, size_t count, size_t *used);
moqt_text_t moqt_control_body(const moqt_control_t *control);
int moqt_read_setup(moqt_text_t body, moqt_text_t *implementation);
int moqt_read_publish(moqt_text_t body, moqt_publish_t *publish);
int moqt_read_request_ok(moqt_text_t body);
int moqt_read_request_error(moqt_text_t body, moqt_end_t *error);
int moqt_read_publish_done(moqt_text_t body, moqt_end_t *done);

int moqt_read_datagram(const void *bytes, size_t count, moqt_object_t *object, moqt_text_t *payload);
void moqt_subgroup_open(moqt_subgroup_t *subgroup, void *room, size_t bytes);
int moqt_subgroup_feed(moqt_subgroup_t *subgroup, const void *bytes, size_t count, size_t *used);
int moqt_subgroup_end(const moqt_subgroup_t *subgroup);
const uint8_t *moqt_subgroup_payload(const moqt_subgroup_t *subgroup);
#ifdef __cplusplus
}
#endif
#endif
