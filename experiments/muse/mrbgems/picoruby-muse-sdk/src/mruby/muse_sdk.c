#include <math.h>
#include <mruby.h>
#include <mruby/array.h>
#include <mruby/class.h>
#include <mruby/hash.h>
#include <mruby/presym.h>
#include <mruby/string.h>
#include <mruby/variable.h>

static mrb_value
to_ruby(mrb_state *mrb, const cJSON *json)
{
  if (cJSON_IsTrue(json)) return mrb_true_value();
  if (cJSON_IsFalse(json)) return mrb_false_value();
  if (cJSON_IsString(json)) return mrb_str_new_cstr(mrb, json->valuestring);
  if (cJSON_IsNumber(json)) {
    double number = json->valuedouble;
    if (floor(number) == number && number >= MRB_INT_MIN && number <= MRB_INT_MAX) {
      return mrb_int_value(mrb, (mrb_int)number);
    }
    return mrb_float_value(mrb, (mrb_float)number);
  }
  const cJSON *child;
  if (cJSON_IsArray(json)) {
    mrb_value array = mrb_ary_new(mrb);
    cJSON_ArrayForEach(child, json) {
      int arena = mrb_gc_arena_save(mrb);
      mrb_ary_push(mrb, array, to_ruby(mrb, child));
      mrb_gc_arena_restore(mrb, arena);
    }
    return array;
  }
  if (cJSON_IsObject(json)) {
    mrb_value hash = mrb_hash_new(mrb);
    cJSON_ArrayForEach(child, json) {
      int arena = mrb_gc_arena_save(mrb);
      mrb_hash_set(mrb, hash, mrb_str_new_cstr(mrb, child->string), to_ruby(mrb, child));
      mrb_gc_arena_restore(mrb, arena);
    }
    return hash;
  }
  return mrb_nil_value();
}

/* Raises nothing: an error is a message, so that the caller can free the tree first. */
static cJSON *to_json(mrb_state *mrb, mrb_value value, int depth, const char **error);

typedef struct {
  cJSON *object;
  int depth;
  const char **error;
} member_context_t;

static int
add_member(mrb_state *mrb, mrb_value key, mrb_value value, void *data)
{
  member_context_t *context = data;
  char name[64];
  const char *string;
  mrb_int length;
  if (mrb_string_p(key)) {
    string = RSTRING_PTR(key);
    length = RSTRING_LEN(key);
  }
  else if (mrb_symbol_p(key)) {
    string = mrb_sym_name_len(mrb, mrb_symbol(key), &length);
  }
  else {
    *context->error = "a key is neither String nor Symbol";
    return 1;
  }
  if (length >= (mrb_int)sizeof(name)) {
    *context->error = "a key is longer than 63 bytes";
    return 1;
  }
  memcpy(name, string, length);
  name[length] = '\0';
  cJSON *member = to_json(mrb, value, context->depth + 1, context->error);
  if (!member) return 1;
  if (!cJSON_AddItemToObject(context->object, name, member)) {
    cJSON_Delete(member);
    *context->error = "out of memory";
    return 1;
  }
  return 0;
}

static cJSON *
string_json(const char *string, mrb_int length)
{
  char *copy = cJSON_malloc(length + 1);
  if (!copy) return NULL;
  memcpy(copy, string, length);
  copy[length] = '\0';
  cJSON *json = cJSON_CreateString(copy);
  cJSON_free(copy);
  return json;
}

static cJSON *
to_json(mrb_state *mrb, mrb_value value, int depth, const char **error)
{
  cJSON *json = NULL;
  if (depth > MUSE_JSON_DEPTH) {
    *error = "nested too deep";
    return NULL;
  }
  if (mrb_nil_p(value)) json = cJSON_CreateNull();
  else if (mrb_true_p(value)) json = cJSON_CreateTrue();
  else if (mrb_false_p(value)) json = cJSON_CreateFalse();
  else if (mrb_integer_p(value)) json = cJSON_CreateNumber((double)mrb_integer(value));
  else if (mrb_float_p(value)) json = cJSON_CreateNumber((double)mrb_float(value));
  else if (mrb_string_p(value)) json = string_json(RSTRING_PTR(value), RSTRING_LEN(value));
  else if (mrb_symbol_p(value)) {
    mrb_int length;
    const char *name = mrb_sym_name_len(mrb, mrb_symbol(value), &length);
    json = string_json(name, length);
  }
  else if (mrb_array_p(value)) {
    json = cJSON_CreateArray();
    for (mrb_int i = 0; json && i < RARRAY_LEN(value); i++) {
      cJSON *item = to_json(mrb, RARRAY_PTR(value)[i], depth + 1, error);
      if (!item) {
        cJSON_Delete(json);
        return NULL;
      }
      cJSON_AddItemToArray(json, item);
    }
  }
  else if (mrb_hash_p(value)) {
    json = cJSON_CreateObject();
    if (json) {
      member_context_t context = { .object = json, .depth = depth, .error = error };
      mrb_hash_foreach(mrb, mrb_hash_ptr(value), add_member, &context);
      if (*error) {
        cJSON_Delete(json);
        return NULL;
      }
    }
  }
  else {
    *error = "a value is not nil, true, false, a number, String, Symbol, Array or Hash";
    return NULL;
  }
  if (!json) *error = "out of memory";
  return json;
}

static cJSON *
json_or_raise(mrb_state *mrb, mrb_value value)
{
  const char *error = NULL;
  cJSON *json = to_json(mrb, value, 0, &error);
  if (!json) mrb_raise(mrb, E_TYPE_ERROR, error);
  return json;
}

static mrb_value
mrb_s__add_command(mrb_state *mrb, mrb_value self)
{
  const char *name, *description;
  mrb_value required, optional;
  mrb_int timeout_ms;
  mrb_get_args(mrb, "zzHHi", &name, &description, &required, &optional, &timeout_ms);
  const char *error = NULL;
  cJSON *required_json = to_json(mrb, required, 0, &error);
  cJSON *optional_json = required_json ? to_json(mrb, optional, 0, &error) : NULL;
  if (!optional_json) {
    cJSON_Delete(required_json);
    mrb_raise(mrb, E_TYPE_ERROR, error);
  }
  int id = MUSE_add_command(name, description, required_json, optional_json, (uint32_t)timeout_ms);
  return id < 0 ? mrb_nil_value() : mrb_int_value(mrb, id);
}

static mrb_value
mrb_s__ready(mrb_state *mrb, mrb_value self)
{
  MUSE_ready();
  return mrb_nil_value();
}

static mrb_value
mrb_s__take(mrb_state *mrb, mrb_value self)
{
  muse_request_t request;
  if (!MUSE_take(&request)) return mrb_nil_value();
  mrb_value taken = mrb_ary_new_capa(mrb, 3);
  mrb_ary_push(mrb, taken, mrb_int_value(mrb, request.slot));
  mrb_ary_push(mrb, taken, mrb_int_value(mrb, request.command));
  mrb_ary_push(mrb, taken, request.params ? to_ruby(mrb, request.params) : mrb_hash_new(mrb));
  return taken;
}

static mrb_value
mrb_s__reply(mrb_state *mrb, mrb_value self)
{
  mrb_int slot;
  mrb_value payload;
  mrb_get_args(mrb, "iH", &slot, &payload);
  return mrb_bool_value(MUSE_reply((int)slot, json_or_raise(mrb, payload)));
}

static mrb_value
mrb_s__fail(mrb_state *mrb, mrb_value self)
{
  mrb_int slot;
  const char *code, *message;
  mrb_get_args(mrb, "izz", &slot, &code, &message);
  return mrb_bool_value(MUSE_fail((int)slot, code, message));
}

void
mrb_picoruby_muse_sdk_gem_init(mrb_state *mrb)
{
  struct RClass *module_Muse = mrb_define_module_id(mrb, MRB_SYM(Muse));
  mrb_define_module_function_id(mrb, module_Muse, MRB_SYM(_add_command), mrb_s__add_command, MRB_ARGS_REQ(5));
  mrb_define_module_function_id(mrb, module_Muse, MRB_SYM(_ready), mrb_s__ready, MRB_ARGS_NONE());
  mrb_define_module_function_id(mrb, module_Muse, MRB_SYM(_take), mrb_s__take, MRB_ARGS_NONE());
  mrb_define_module_function_id(mrb, module_Muse, MRB_SYM(_reply), mrb_s__reply, MRB_ARGS_REQ(2));
  mrb_define_module_function_id(mrb, module_Muse, MRB_SYM(_fail), mrb_s__fail, MRB_ARGS_REQ(3));
}

void
mrb_picoruby_muse_sdk_gem_final(mrb_state *mrb)
{
}
