/* HAP::Crypto: Monocypher (lib/monocypher) for HAP and for keeping its keys, and no algorithm of its own. */

#include <stdlib.h>
#include <string.h>

#include <mruby.h>
#include <mruby/class.h>
#include <mruby/error.h>
#include <mruby/presym.h>
#include <mruby/string.h>

#include "monocypher.h"
#include "monocypher-ed25519.h"

#define KEY_SIZE 32
#define NONCE_SIZE 12
#define TAG_SIZE 16
#define HASH_SIZE 64
#define SIGNATURE_SIZE 64

static uint8_t *
bytes(mrb_value string)
{
  return (uint8_t *)RSTRING_PTR(string);
}

static void
check_size(mrb_state *mrb, const char *name, mrb_value string, mrb_int size)
{
  if (RSTRING_LEN(string) != size) {
    mrb_raisef(mrb, E_ARGUMENT_ERROR, "%s has %i bytes, not %i", name, RSTRING_LEN(string), size);
  }
}

static mrb_value
mrb_s_sha512(mrb_state *mrb, mrb_value self)
{
  mrb_value message;
  mrb_get_args(mrb, "S", &message);
  uint8_t hash[HASH_SIZE];
  crypto_sha512(hash, bytes(message), RSTRING_LEN(message));
  return mrb_str_new(mrb, (const char *)hash, HASH_SIZE);
}

static mrb_value
mrb_s_hkdf(mrb_state *mrb, mrb_value self)
{
  mrb_value secret, salt, info;
  mrb_get_args(mrb, "SSS", &secret, &salt, &info);
  mrb_value key = mrb_str_new(mrb, NULL, KEY_SIZE);
  crypto_sha512_hkdf(bytes(key), KEY_SIZE, bytes(secret), RSTRING_LEN(secret),
                     bytes(salt), RSTRING_LEN(salt), bytes(info), RSTRING_LEN(info));
  return key;
}

/* A key from a passphrase: Argon2id of RFC 9106 with one lane. It takes that many KiB of memory while it runs. */
static mrb_value
mrb_s_argon2id(mrb_state *mrb, mrb_value self)
{
  mrb_value passphrase, salt;
  mrb_int kibibytes, passes;
  mrb_get_args(mrb, "SSii", &passphrase, &salt, &kibibytes, &passes);
  if (kibibytes < 8 || MRB_INT_MAX / 1024 < kibibytes || passes < 1 || RSTRING_LEN(salt) < 8) {
    mrb_raise(mrb, E_ARGUMENT_ERROR, "Argon2id needs 8 KiB, one pass and a salt of 8 bytes at least");
  }
  mrb_value key = mrb_str_new(mrb, NULL, KEY_SIZE);
  void *work_area = malloc((size_t)kibibytes * 1024);
  if (work_area == NULL) {
    mrb_raise(mrb, E_RUNTIME_ERROR, "not enough memory for Argon2id");
  }
  crypto_argon2_config config = {
    .algorithm = CRYPTO_ARGON2_ID, .nb_blocks = (uint32_t)kibibytes, .nb_passes = (uint32_t)passes, .nb_lanes = 1
  };
  crypto_argon2_inputs inputs = {
    .pass = bytes(passphrase), .pass_size = (uint32_t)RSTRING_LEN(passphrase),
    .salt = bytes(salt), .salt_size = (uint32_t)RSTRING_LEN(salt)
  };
  crypto_argon2(bytes(key), KEY_SIZE, work_area, config, inputs, crypto_argon2_no_extras);
  free(work_area);
  return key;
}

/* ChaCha20-Poly1305 of RFC 8439. Only the first write after crypto_aead_init_ietf is that, so each message has its own. */
static void
aead_init(mrb_state *mrb, crypto_aead_ctx *context, mrb_value key, mrb_value nonce)
{
  check_size(mrb, "key", key, KEY_SIZE);
  if (NONCE_SIZE < RSTRING_LEN(nonce)) {
    mrb_raise(mrb, E_ARGUMENT_ERROR, "nonce is longer than 12 bytes");
  }
  uint8_t padded[NONCE_SIZE] = {0};
  memcpy(padded + NONCE_SIZE - RSTRING_LEN(nonce), bytes(nonce), RSTRING_LEN(nonce));
  crypto_aead_init_ietf(context, bytes(key), padded);
}

static mrb_value
mrb_s_seal(mrb_state *mrb, mrb_value self)
{
  mrb_value key, nonce, plain;
  const char *aad = NULL;
  mrb_int aad_size = 0;
  mrb_get_args(mrb, "SSS|s", &key, &nonce, &plain, &aad, &aad_size);
  crypto_aead_ctx context;
  aead_init(mrb, &context, key, nonce);
  mrb_int size = RSTRING_LEN(plain);
  mrb_value sealed = mrb_str_new(mrb, NULL, size + TAG_SIZE);
  crypto_aead_write(&context, bytes(sealed), bytes(sealed) + size, (const uint8_t *)aad, aad_size, bytes(plain), size);
  crypto_wipe(&context, sizeof(context));
  return sealed;
}

/* Returns nil when the message is not authentic. */
static mrb_value
mrb_s_open(mrb_state *mrb, mrb_value self)
{
  mrb_value key, nonce, sealed;
  const char *aad = NULL;
  mrb_int aad_size = 0;
  mrb_get_args(mrb, "SSS|s", &key, &nonce, &sealed, &aad, &aad_size);
  mrb_int size = RSTRING_LEN(sealed) - TAG_SIZE;
  if (size < 0) {
    return mrb_nil_value();
  }
  crypto_aead_ctx context;
  aead_init(mrb, &context, key, nonce);
  mrb_value plain = mrb_str_new(mrb, NULL, size);
  int failed = crypto_aead_read(&context, bytes(plain), bytes(sealed) + size, (const uint8_t *)aad, aad_size,
                                bytes(sealed), size);
  crypto_wipe(&context, sizeof(context));
  return failed ? mrb_nil_value() : plain;
}

static mrb_value
mrb_s_x25519_public_key(mrb_state *mrb, mrb_value self)
{
  mrb_value secret;
  mrb_get_args(mrb, "S", &secret);
  check_size(mrb, "secret key", secret, KEY_SIZE);
  mrb_value key = mrb_str_new(mrb, NULL, KEY_SIZE);
  crypto_x25519_public_key(bytes(key), bytes(secret));
  return key;
}

static mrb_value
mrb_s_x25519(mrb_state *mrb, mrb_value self)
{
  mrb_value secret, theirs;
  mrb_get_args(mrb, "SS", &secret, &theirs);
  check_size(mrb, "secret key", secret, KEY_SIZE);
  check_size(mrb, "public key", theirs, KEY_SIZE);
  mrb_value shared = mrb_str_new(mrb, NULL, KEY_SIZE);
  crypto_x25519(bytes(shared), bytes(secret), bytes(theirs));
  return shared;
}

/* Monocypher wipes the seed that it is given, so it gets a copy. */
static void
ed25519_key_pair(mrb_state *mrb, uint8_t secret_key[64], uint8_t public_key[32], mrb_value seed)
{
  check_size(mrb, "seed", seed, KEY_SIZE);
  uint8_t copy[KEY_SIZE];
  memcpy(copy, bytes(seed), KEY_SIZE);
  crypto_ed25519_key_pair(secret_key, public_key, copy);
}

static mrb_value
mrb_s_ed25519_public_key(mrb_state *mrb, mrb_value self)
{
  mrb_value seed;
  mrb_get_args(mrb, "S", &seed);
  uint8_t secret_key[64], public_key[KEY_SIZE];
  ed25519_key_pair(mrb, secret_key, public_key, seed);
  crypto_wipe(secret_key, sizeof(secret_key));
  return mrb_str_new(mrb, (const char *)public_key, KEY_SIZE);
}

static mrb_value
mrb_s_ed25519_sign(mrb_state *mrb, mrb_value self)
{
  mrb_value seed, message;
  mrb_get_args(mrb, "SS", &seed, &message);
  uint8_t secret_key[64], public_key[KEY_SIZE], signature[SIGNATURE_SIZE];
  ed25519_key_pair(mrb, secret_key, public_key, seed);
  crypto_ed25519_sign(signature, secret_key, bytes(message), RSTRING_LEN(message));
  crypto_wipe(secret_key, sizeof(secret_key));
  return mrb_str_new(mrb, (const char *)signature, SIGNATURE_SIZE);
}

static mrb_value
mrb_s_ed25519_verify(mrb_state *mrb, mrb_value self)
{
  mrb_value key, signature, message;
  mrb_get_args(mrb, "SSS", &key, &signature, &message);
  check_size(mrb, "public key", key, KEY_SIZE);
  check_size(mrb, "signature", signature, SIGNATURE_SIZE);
  return mrb_bool_value(crypto_ed25519_check(bytes(signature), bytes(key), bytes(message), RSTRING_LEN(message)) == 0);
}

void
mrb_picoruby_hap_gem_init(mrb_state *mrb)
{
  struct RClass *module_HAP = mrb_define_module_id(mrb, MRB_SYM(HAP));
  struct RClass *module_Crypto = mrb_define_module_under_id(mrb, module_HAP, MRB_SYM(Crypto));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(sha512), mrb_s_sha512, MRB_ARGS_REQ(1));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(hkdf), mrb_s_hkdf, MRB_ARGS_REQ(3));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(argon2id), mrb_s_argon2id, MRB_ARGS_REQ(4));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(seal), mrb_s_seal, MRB_ARGS_ARG(3, 1));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(open), mrb_s_open, MRB_ARGS_ARG(3, 1));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(x25519_public_key), mrb_s_x25519_public_key, MRB_ARGS_REQ(1));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(x25519), mrb_s_x25519, MRB_ARGS_REQ(2));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(ed25519_public_key), mrb_s_ed25519_public_key, MRB_ARGS_REQ(1));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(ed25519_sign), mrb_s_ed25519_sign, MRB_ARGS_REQ(2));
  mrb_define_module_function_id(mrb, module_Crypto, MRB_SYM(ed25519_verify), mrb_s_ed25519_verify, MRB_ARGS_REQ(3));
}

void
mrb_picoruby_hap_gem_final(mrb_state *mrb)
{
}
