#include <math.h>
#include <mruby.h>
#include <mruby/array.h>
#include <mruby/presym.h>

static mrb_value
mrb_s__setup(mrb_state *mrb, mrb_value self)
{
  const char *name, *setup_code, *setup_id, *version;
  mrb_get_args(mrb, "zzzz", &name, &setup_code, &setup_id, &version);
  return mrb_bool_value(HOMEKIT_setup(name, setup_code, setup_id, version));
}

static float
to_number(mrb_state *mrb, mrb_value value)
{
  if (mrb_true_p(value)) return 1;
  if (mrb_false_p(value)) return 0;
  if (mrb_nil_p(value)) return NAN;
  return (float)mrb_as_float(mrb, value);
}

static void
to_numbers(mrb_state *mrb, const mrb_value *given, mrb_int count, float values[HOMEKIT_MAX_VALUES])
{
  for (int i = 0; i < HOMEKIT_MAX_VALUES; i++) {
    values[i] = i < count ? to_number(mrb, given[i]) : NAN;
  }
}

static mrb_value
mrb_s__add(mrb_state *mrb, mrb_value self)
{
  mrb_int kind, count;
  const char *name;
  const mrb_value *given;
  float values[HOMEKIT_MAX_VALUES];
  mrb_get_args(mrb, "iz*", &kind, &name, &given, &count);
  to_numbers(mrb, given, count, values);
  int id = HOMEKIT_add((homekit_kind_t)kind, name, values);
  return id < 0 ? mrb_nil_value() : mrb_int_value(mrb, id);
}

static mrb_value
mrb_s__start(mrb_state *mrb, mrb_value self)
{
  return mrb_bool_value(HOMEKIT_start());
}

static mrb_value
mrb_s__take_write(mrb_state *mrb, mrb_value self)
{
  homekit_write_t write;
  if (!HOMEKIT_take_write(&write)) {
    return mrb_nil_value();
  }
  mrb_value array = mrb_ary_new_capa(mrb, 1 + write.count);
  mrb_ary_push(mrb, array, mrb_int_value(mrb, write.id));
  mrb_ary_push(mrb, array, mrb_bool_value(write.values[0] != 0));
  for (int i = 1; i < write.count; i++) {
    mrb_ary_push(mrb, array, mrb_int_value(mrb, lroundf(write.values[i])));
  }
  return array;
}

static mrb_value
mrb_s__update(mrb_state *mrb, mrb_value self)
{
  mrb_int id, count;
  const mrb_value *given;
  float values[HOMEKIT_MAX_VALUES];
  mrb_get_args(mrb, "i*", &id, &given, &count);
  to_numbers(mrb, given, count, values);
  return mrb_bool_value(HOMEKIT_update((int)id, values));
}

void
mrb_picoruby_homekit_gem_init(mrb_state *mrb)
{
  struct RClass *module_HomeKit = mrb_define_module_id(mrb, MRB_SYM(HomeKit));
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_setup), mrb_s__setup, MRB_ARGS_REQ(4));
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_add), mrb_s__add, MRB_ARGS_REQ(2) | MRB_ARGS_REST());
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_start), mrb_s__start, MRB_ARGS_NONE());
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_take_write), mrb_s__take_write, MRB_ARGS_NONE());
  mrb_define_module_function_id(mrb, module_HomeKit, MRB_SYM(_update), mrb_s__update, MRB_ARGS_REQ(1) | MRB_ARGS_REST());
}

void
mrb_picoruby_homekit_gem_final(mrb_state *mrb)
{
}
