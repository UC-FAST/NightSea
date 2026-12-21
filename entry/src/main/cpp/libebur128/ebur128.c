/* See COPYING file for copyright and license details. */

/*
 * Trimmed from libebur128 1.2.6 for NightSea.
 * Retained feature set: integrated loudness (EBUR128_MODE_I) and sample peak
 * (EBUR128_MODE_SAMPLE_PEAK) for mono/stereo float PCM input only.
 * Removed: True Peak interpolation/resampling, LRA/short-term blocks,
 * histogram mode, short/int/double input, unused APIs, pthread_once.
 */

#include "ebur128.h"

#include <assert.h>
#include <float.h>
#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* This can be replaced by any BSD-like queue implementation. */
#include <sys/queue.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#define CHECK_ERROR(condition, errorcode, goto_point)                          \
  if ((condition)) {                                                           \
    errcode = (errorcode);                                                     \
    goto goto_point;                                                           \
  }

#if defined(_MSC_VER)
#define EBUR128_FORCE_INLINE __forceinline
#elif defined(__GNUC__) || defined(__clang__)
#define EBUR128_FORCE_INLINE __inline__ __attribute__((always_inline))
#else
#define EBUR128_FORCE_INLINE
#endif

static int safe_size_mul(size_t* out, size_t nmemb, size_t size) {
  /* Adapted from OpenBSD reallocarray. */
#define MUL_NO_OVERFLOW (((size_t) 1) << (sizeof(size_t) * 4))
  if ((nmemb >= MUL_NO_OVERFLOW ||
       size >= MUL_NO_OVERFLOW) && /* LCOV_EXCL_BR_LINE */
      nmemb > 0 &&                 /* LCOV_EXCL_BR_LINE */
      ((size_t) (-1)) / nmemb < size) {
    return EBUR128_ERROR_NOMEM;
  }
#undef MUL_NO_OVERFLOW
  *out = nmemb * size;
  return EBUR128_SUCCESS;
}

/* Computes (a * b) / 1000. Returns EBUR128_ERROR_NOMEM if the result
 * cannot be represented as unsigned long. */
static int mul_div_1000(unsigned long* out, unsigned long a, unsigned long b) {
  unsigned long a_hi, a_lo;
  unsigned long b_hi, b_lo;
  unsigned long term1, term2, term3, term4;

  /* Split a and b into (q * 1000 + r) */
  a_hi = a / 1000UL;
  a_lo = a % 1000UL;
  b_hi = b / 1000UL;
  b_lo = b % 1000UL;

  /*
   * Algebraic expansion of (a * b) / 1000:
   *
   *   (a * b) / 1000
   * = (a_hi * 1000 + a_lo) * (b_hi * 1000 + b_lo) / 1000
   * =   ( a_hi * b_hi * 1000)   // term1
   *   + ( a_hi * b_lo)          // term2
   *   + ( a_lo * b_hi)          // term3
   *   + ((a_lo * b_lo) / 1000)  // term4
   */

  /* Check term1: a_hi * b_hi * 1000 */
  if (a_hi > 0UL && b_hi > (ULONG_MAX / 1000UL) / a_hi) {
    return EBUR128_ERROR_NOMEM;
  }
  term1 = a_hi * b_hi * 1000UL;

  /* Safe from overflow */
  term2 = a_hi * b_lo;
  term3 = a_lo * b_hi;
  term4 = (a_lo * b_lo) / 1000UL;

  /* Safely sum all four terms */
#define ADD_TERM(term)                                                         \
  do {                                                                         \
    if (term1 > ULONG_MAX - (term)) {                                          \
      return EBUR128_ERROR_NOMEM;                                              \
    }                                                                          \
    term1 += (term);                                                           \
  } while (0)

  ADD_TERM(term2);
  ADD_TERM(term3); /* LCOV_EXCL_BR_LINE */
  ADD_TERM(term4); /* LCOV_EXCL_BR_LINE */

#undef ADD_TERM

  *out = term1;
  return EBUR128_SUCCESS;
}

static int calculate_interval_frames(size_t* out,
                                     unsigned long samplerate,
                                     unsigned long window,
                                     unsigned long frames_in_100ms) {
  int errcode;
  unsigned long tmp;

  errcode = mul_div_1000(&tmp, samplerate, window);
  CHECK_ERROR(errcode, errcode, exit)

  if (tmp > ((size_t) -1) - frames_in_100ms) {
    errcode = EBUR128_ERROR_NOMEM;
    goto exit;
  }

  /* round up to multiple of frames_in_100ms */
  if (tmp % frames_in_100ms) {
    tmp = (tmp + frames_in_100ms) - (tmp % frames_in_100ms);
  }

  *out = (size_t) tmp;

exit:
  return errcode;
}

STAILQ_HEAD(ebur128_double_queue, ebur128_dq_entry);
struct ebur128_dq_entry {
  double z;
  STAILQ_ENTRY(ebur128_dq_entry) entries;
};

#define FILTER_STATE_SIZE 5

/** BS.1770 filter state. */
typedef double filter_state[FILTER_STATE_SIZE];

/** Cached energy for one 100 ms block. */
struct ebur128_block_energy {
  /** Channel-weighted energy of the block. */
  double energy;
  /** Whether the cached energy needs to be recomputed. */
  unsigned char dirty;
};

typedef void (*ebur128_energy_chunk_fn)(ebur128_state* st,
                                        void* context,
                                        size_t position,
                                        size_t chunk_number,
                                        size_t position_in_chunk,
                                        size_t take);

struct ebur128_state_internal {
  /** Filtered audio data (used as ring buffer). */
  double* audio_data;
  /** Size of audio_data array in frames. */
  size_t audio_data_frames;
  /** Current frame index into audio_data. Always smaller than
   * `audio_data_frames` */
  size_t audio_data_frame_index;
  /** How many frames are needed for a gating block. Will correspond to 400ms
   *  of audio at initialization, and 100ms after the first block (75% overlap
   *  as specified in the 2011 revision of BS1770). */
  unsigned long needed_frames;
  /** The channel map. Has as many elements as there are channels. */
  int* channel_map;
  /** How many frames fit in 100ms (rounded). */
  unsigned long frames_in_100ms;
  /** BS.1770 filter coefficients (nominator). */
  double b[5];
  /** BS.1770 filter coefficients (denominator). */
  double a[5];
  /** one filter_state per channel. */
  filter_state* v;
  /** Linked list of block energies. */
  struct ebur128_double_queue block_list;
  unsigned long block_list_max;
  unsigned long block_list_size;
  /** Maximum sample peak, one per channel */
  double* sample_peak;
  double* prev_sample_peak;
  /** Absolute gate threshold energy (-70 LUFS). */
  double gate_energy_threshold;
  /** Cached energy for each 100 ms block. */
  struct ebur128_block_energy* block_energy_cache;
  /** Number of 100 ms blocks in audio_data. */
  size_t block_energy_cache_size;
};

/*
 * Allocates a zeroed out piece of memory for `audio_data` appropriate for `st`.
 *
 * These must be set:
 *
 * - `st->samplerate`
 * - `st->d->frames_in_100ms`
 * - `st->channels`
 */
static int ebur128_create_audio_data(double** audio_data,
                                     size_t* audio_data_frames,
                                     const ebur128_state* st,
                                     unsigned long window) {
  int errcode;

  errcode = calculate_interval_frames(audio_data_frames, st->samplerate, window,
                                      st->d->frames_in_100ms);
  CHECK_ERROR(errcode, errcode, exit)

  {
    size_t audio_data_size;

    errcode = safe_size_mul(&audio_data_size, *audio_data_frames,
                            st->channels * sizeof(double));
    CHECK_ERROR(errcode, errcode, exit)

    *audio_data = (double*) malloc(audio_data_size);
    CHECK_ERROR(!*audio_data, EBUR128_ERROR_NOMEM, exit)
  }

  {
    size_t j;

    for (j = 0; j < *audio_data_frames * st->channels; ++j) {
      (*audio_data)[j] = 0.0;
    }
  }

exit:
  return errcode;
}

static int ebur128_create_energy_cache(struct ebur128_block_energy** cache,
                                       size_t* block_count,
                                       const ebur128_state* st,
                                       size_t audio_data_frames) {
  size_t blocks = audio_data_frames / st->d->frames_in_100ms;

  *cache = (struct ebur128_block_energy*) calloc(
      blocks, sizeof(struct ebur128_block_energy));
  if (!*cache) {
    return EBUR128_ERROR_NOMEM;
  }

  *block_count = blocks;
  return EBUR128_SUCCESS;
}

/*
 * (Re-)Initializes:
 *
 * - `st->d->audio_data`
 * - `st->d->audio_data_frames`
 * - `st->d->needed_frames`
 * - `st->d->audio_data_frame_index`
 *
 * ...appropriately.
 *
 * These must be set in `st`:
 *
 * - `st->samplerate`
 * - `st->d->frames_in_100ms`
 * - `st->channels`
 * - `st->d->audio_data` (either `NULL` or valid pointer)
 */
static int ebur128_reinitialize_audio_data(ebur128_state* st,
                                           unsigned long window) {
  int errcode;
  double* audio_data = NULL;
  struct ebur128_block_energy* block_energy_cache = NULL;
  size_t audio_data_frames = 0;
  size_t block_energy_cache_size = 0;

  errcode =
      ebur128_create_audio_data(&audio_data, &audio_data_frames, st, window);
  CHECK_ERROR(errcode, errcode, exit)

  errcode = ebur128_create_energy_cache(
      &block_energy_cache, &block_energy_cache_size, st, audio_data_frames);
  CHECK_ERROR(errcode, errcode, free_audio_data)

  free(st->d->audio_data);
  free(st->d->block_energy_cache);
  st->d->audio_data = audio_data;
  st->d->audio_data_frames = audio_data_frames;
  st->d->block_energy_cache = block_energy_cache;
  st->d->block_energy_cache_size = block_energy_cache_size;

  /* the first block needs 400ms of audio data */
  st->d->needed_frames = st->d->frames_in_100ms * 4;
  /* start at the beginning of the buffer */
  st->d->audio_data_frame_index = 0;

  return EBUR128_SUCCESS;

free_audio_data:
  free(audio_data);
exit:
  return errcode;
}

static int ebur128_init_filter(ebur128_state* st) {
  int errcode = EBUR128_SUCCESS;
  int i, j;

  double f0 = 1681.974450955533;
  double G = 3.999843853973347;
  double Q = 0.7071752369554196;

  double K = tan(M_PI * f0 / (double) st->samplerate);
  double Vh = pow(10.0, G / 20.0);
  double Vb = pow(Vh, 0.4996667741545416);

  double pb[3] = {0.0, 0.0, 0.0};
  double pa[3] = {1.0, 0.0, 0.0};
  double rb[3] = {1.0, -2.0, 1.0};
  double ra[3] = {1.0, 0.0, 0.0};

  double a0 = 1.0 + K / Q + K * K;
  pb[0] = (Vh + Vb * K / Q + K * K) / a0;
  pb[1] = 2.0 * (K * K - Vh) / a0;
  pb[2] = (Vh - Vb * K / Q + K * K) / a0;
  pa[1] = 2.0 * (K * K - 1.0) / a0;
  pa[2] = (1.0 - K / Q + K * K) / a0;

  f0 = 38.13547087602444;
  Q = 0.5003270373238773;
  K = tan(M_PI * f0 / (double) st->samplerate);

  ra[1] = 2.0 * (K * K - 1.0) / (1.0 + K / Q + K * K);
  ra[2] = (1.0 - K / Q + K * K) / (1.0 + K / Q + K * K);

  st->d->b[0] = pb[0] * rb[0];
  st->d->b[1] = pb[0] * rb[1] + pb[1] * rb[0];
  st->d->b[2] = pb[0] * rb[2] + pb[1] * rb[1] + pb[2] * rb[0];
  st->d->b[3] = pb[1] * rb[2] + pb[2] * rb[1];
  st->d->b[4] = pb[2] * rb[2];

  st->d->a[0] = pa[0] * ra[0];
  st->d->a[1] = pa[0] * ra[1] + pa[1] * ra[0];
  st->d->a[2] = pa[0] * ra[2] + pa[1] * ra[1] + pa[2] * ra[0];
  st->d->a[3] = pa[1] * ra[2] + pa[2] * ra[1];
  st->d->a[4] = pa[2] * ra[2];

  st->d->v = (filter_state*) malloc(st->channels * sizeof(filter_state));
  CHECK_ERROR(!st->d->v, EBUR128_ERROR_NOMEM, exit);
  for (i = 0; i < (int) st->channels; ++i) {
    for (j = 0; j < FILTER_STATE_SIZE; ++j) {
      st->d->v[i][j] = 0.0;
    }
  }

exit:
  return errcode;
}

static int ebur128_init_channel_map(ebur128_state* st) {
  st->d->channel_map = (int*) malloc(st->channels * sizeof(int));
  if (!st->d->channel_map) {
    return EBUR128_ERROR_NOMEM;
  }
  st->d->channel_map[0] = EBUR128_LEFT;
  if (st->channels == 2) {
    st->d->channel_map[1] = EBUR128_RIGHT;
  }
  return EBUR128_SUCCESS;
}

static void ebur128_free_state(ebur128_state* st) {
  struct ebur128_dq_entry* entry;
  if (st == NULL) {
    return;
  }
  if (st->d != NULL) {
    free(st->d->v);
    free(st->d->audio_data);
    free(st->d->block_energy_cache);
    free(st->d->channel_map);
    free(st->d->sample_peak);
    free(st->d->prev_sample_peak);
    while (!STAILQ_EMPTY(&st->d->block_list)) {
      entry = STAILQ_FIRST(&st->d->block_list);
      STAILQ_REMOVE_HEAD(&st->d->block_list, entries);
      free(entry);
    }
    free(st->d);
  }
  free(st);
}

#define VALIDATE_MAX_SAMPLERATE (2822400)

ebur128_state*
ebur128_init(unsigned int channels, unsigned long samplerate, int mode) {
  ebur128_state* st;

  if (channels != 1 && channels != 2) {
    return NULL;
  }
  if (samplerate < 16 || samplerate > VALIDATE_MAX_SAMPLERATE) {
    return NULL;
  }
  if ((mode & EBUR128_MODE_M) != EBUR128_MODE_M) {
    return NULL;
  }

  st = (ebur128_state*) calloc(1, sizeof(ebur128_state));
  if (!st) {
    return NULL;
  }
  st->d = (struct ebur128_state_internal*) calloc(
      1, sizeof(struct ebur128_state_internal));
  if (!st->d) {
    free(st);
    return NULL;
  }
  STAILQ_INIT(&st->d->block_list);
  st->channels = channels;
  st->samplerate = samplerate;
  st->mode = mode;

  if (ebur128_init_channel_map(st) != EBUR128_SUCCESS) {
    ebur128_free_state(st);
    return NULL;
  }
  st->d->sample_peak = (double*) calloc(channels, sizeof(double));
  st->d->prev_sample_peak = (double*) calloc(channels, sizeof(double));
  if (!st->d->sample_peak || !st->d->prev_sample_peak) {
    ebur128_free_state(st);
    return NULL;
  }

  st->d->frames_in_100ms = (st->samplerate + 5) / 10;
  st->d->block_list_max = ULONG_MAX / 100;
  st->d->block_list_size = 0;
  st->d->gate_energy_threshold = pow(10.0, (-70.0 + 0.691) / 10.0);

  if (ebur128_reinitialize_audio_data(st, 400) != EBUR128_SUCCESS) {
    ebur128_free_state(st);
    return NULL;
  }
  if (ebur128_init_filter(st) != EBUR128_SUCCESS) {
    ebur128_free_state(st);
    return NULL;
  }

  return st;
}

void ebur128_destroy(ebur128_state** st) {
  if (st == NULL || *st == NULL) {
    return;
  }
  ebur128_free_state(*st);
  *st = NULL;
}

#if (defined(__aarch64__) || defined(__arm64__)) && !defined(_MSC_VER)
#define EBUR128_FPCR_FZ (1ULL << 24)
static unsigned long long ebur128_get_fpcr(void) {
  unsigned long long fpcr;
  __asm__ __volatile__("mrs %0, fpcr" : "=r"(fpcr) : : "memory");
  return fpcr;
}
static void ebur128_set_fpcr(unsigned long long fpcr) {
  __asm__ __volatile__("msr fpcr, %0" : : "r"(fpcr) : "memory");
}
#define TURN_ON_FTZ                                                            \
  unsigned long long fpcr = ebur128_get_fpcr();                                \
  ebur128_set_fpcr(fpcr | EBUR128_FPCR_FZ)
#define TURN_OFF_FTZ ebur128_set_fpcr(fpcr)
#define FLUSH_MANUALLY(v1, v2, v3, v4)
#elif defined(__SSE2_MATH__) || defined(_M_X64) || _M_IX86_FP >= 2
#include <xmmintrin.h>
#define TURN_ON_FTZ                                                            \
  unsigned int mxcsr = _mm_getcsr();                                           \
  _mm_setcsr(mxcsr | _MM_FLUSH_ZERO_ON)
#define TURN_OFF_FTZ _mm_setcsr(mxcsr)
#define FLUSH_MANUALLY(v1, v2, v3, v4)
#else
#warning \
    "manual FTZ is being used, please enable SSE2 (-msse2 -mfpmath=sse) or use AArch64"
#define TURN_ON_FTZ
#define TURN_OFF_FTZ
#define FLUSH_MANUALLY(v1, v2, v3, v4)                                         \
  do {                                                                         \
    (v4) = fabs(v4) < DBL_MIN ? 0.0 : (v4);                                    \
    (v3) = fabs(v3) < DBL_MIN ? 0.0 : (v3);                                    \
    (v2) = fabs(v2) < DBL_MIN ? 0.0 : (v2);                                    \
    (v1) = fabs(v1) < DBL_MIN ? 0.0 : (v1);                                    \
  } while (0)
#endif

static void ebur128_invalidate_all_energy_cache(ebur128_state* st) {
  size_t i;

  for (i = 0; i < st->d->block_energy_cache_size; ++i) {
    st->d->block_energy_cache[i].dirty = 1;
  }
}

/*
 * Iterates over `audio_data_frames`, starting at frame `start_frame`, for
 * `frames` frames in total.
 *
 * Calls `callback` with chunks of maximum 100ms, where the boundaries
 * are determined by dividing the `audio_data_frames` ring buffer in 100ms
 * chunks.
 *
 * The first and last calls to `callback` may contain less than 100ms of audio
 * data. All other calls are always full 100ms chunks.
 */
static void ebur128_for_each_energy_chunk(ebur128_state* st,
                                          void* context,
                                          size_t start_frame,
                                          size_t frames,
                                          ebur128_energy_chunk_fn callback) {
  const size_t frames_per_chunk = st->d->frames_in_100ms;
  const size_t audio_data_frames = st->d->audio_data_frames;
  size_t position = start_frame;
  size_t remaining = frames;

  assert(position != audio_data_frames);
  assert(frames <= audio_data_frames);

  while (remaining > 0) {
    size_t chunk_number = position / frames_per_chunk;
    size_t position_in_chunk = position % frames_per_chunk;
    size_t take = frames_per_chunk - position_in_chunk;

    if (take > remaining) {
      take = remaining;
    }
    callback(st, context, position, chunk_number, position_in_chunk, take);
    position = (position + take) % audio_data_frames;
    remaining -= take;
  }
}

static void ebur128_invalidate_energy_cache_chunk(ebur128_state* st,
                                                  void* context,
                                                  size_t position,
                                                  size_t chunk_number,
                                                  size_t position_in_chunk,
                                                  size_t take) {
  st->d->block_energy_cache[chunk_number].dirty = 1;
  (void) context;
  (void) position;
  (void) position_in_chunk;
  (void) take;
}

static void ebur128_invalidate_energy_cache(ebur128_state* st,
                                            size_t start_frame,
                                            size_t frames) {
  ebur128_for_each_energy_chunk(st, NULL, start_frame, frames,
                                ebur128_invalidate_energy_cache_chunk);
}

static EBUR128_FORCE_INLINE void ebur128_filter_impl(ebur128_state* st,
                                                     const void* context,
                                                     double (*src)(const void*,
                                                                   size_t),
                                                     size_t frames,
                                                     double scaling_factor) {
  const size_t channels = st->channels;
  double* audio_data =
      st->d->audio_data + st->d->audio_data_frame_index * channels;
  size_t i, c;

  ebur128_invalidate_energy_cache(st, st->d->audio_data_frame_index, frames);

  TURN_ON_FTZ;

  if ((st->mode & EBUR128_MODE_SAMPLE_PEAK) == EBUR128_MODE_SAMPLE_PEAK) {
    for (c = 0; c < channels; ++c) {
      double max = 0.0;
      for (i = 0; i < frames; ++i) {
        double absolute = fabs(src(context, i * st->channels + c));
        if (absolute > max) {
          max = absolute;
        }
      }
      max /= scaling_factor;
      if (max > st->d->prev_sample_peak[c]) {
        st->d->prev_sample_peak[c] = max;
      }
    }
  }

  {
    const double b[5] = {
        st->d->b[0], st->d->b[1], st->d->b[2], st->d->b[3], st->d->b[4],
    };
    const double a[5] = {
        st->d->a[0], st->d->a[1], st->d->a[2], st->d->a[3], st->d->a[4],
    };

    for (c = 0; c < channels; ++c) {
      double v[5];

      if (st->d->channel_map[c] == EBUR128_UNUSED) {
        continue;
      }

      memcpy(v, &st->d->v[c], 5 * sizeof(double));
      for (i = 0; i < frames; ++i) {
        double input = src(context, i * channels + c) / scaling_factor;
        v[0] =            /**/
            input -       /**/
            a[1] * v[1] - /**/
            a[2] * v[2] - /**/
            a[3] * v[3] - /**/
            a[4] * v[4];
        audio_data[i * channels + c] = /**/
            b[0] * v[0] +              /**/
            b[1] * v[1] +              /**/
            b[2] * v[2] +              /**/
            b[3] * v[3] +              /**/
            b[4] * v[4];               /**/
        v[4] = v[3];
        v[3] = v[2];
        v[2] = v[1];
        v[1] = v[0];
      }
      FLUSH_MANUALLY(v1, v2, v3, v4);
      memcpy(&st->d->v[c], v, 5 * sizeof(double));
    }
  }

  TURN_OFF_FTZ;
}

static double ebur128_filter_src_float(const void* src, size_t i) {
  return (double) ((const float*) src)[i];
}

static void ebur128_filter_float(ebur128_state* st, const float* src,
                                 size_t frames) {
  static const double scaling_factor = 1.0;
  ebur128_filter_impl(st, src, ebur128_filter_src_float, frames,
                      scaling_factor);
}

static double ebur128_energy_to_loudness(double energy) {
  return 10 * (log(energy) / log(10.0)) - 0.691;
}

static double ebur128_energy_over_frames(const ebur128_state* st,
                                         size_t start_frame,
                                         size_t frames) {
  const size_t channels = st->channels;
  const double* data = st->d->audio_data + start_frame * channels;
  double sum = 0.0;
  size_t c;
  size_t i;

  for (c = 0; c < channels; ++c) {
    if (st->d->channel_map[c] != EBUR128_UNUSED) {
      const double* channel_data = data + c;
      double channel_sum = 0.0;
      for (i = 0; i < frames; ++i) {
        double value = channel_data[i * channels];
        channel_sum += value * value;
      }
      sum += channel_sum;
    }
  }

  return sum;
}

static void ebur128_update_energy_cache_chunk(ebur128_state* st,
                                              size_t chunk_number) {
  const size_t frames_per_chunk = st->d->frames_in_100ms;
  struct ebur128_block_energy* cache = st->d->block_energy_cache;

  cache[chunk_number].energy = ebur128_energy_over_frames(
      st, chunk_number * frames_per_chunk, frames_per_chunk);
  cache[chunk_number].dirty = 0;
}

static void ebur128_energy_for_interval_chunk(ebur128_state* st,
                                              void* context,
                                              size_t position,
                                              size_t chunk_number,
                                              size_t position_in_chunk,
                                              size_t take) {
  double* sum = (double*) context;

  if (position_in_chunk == 0 && take == st->d->frames_in_100ms) {
    struct ebur128_block_energy* cache = st->d->block_energy_cache;

    if (cache[chunk_number].dirty) {
      ebur128_update_energy_cache_chunk(st, chunk_number);
    }
    *sum += cache[chunk_number].energy;
  } else {
    *sum += ebur128_energy_over_frames(st, position, take);
  }
}

static double ebur128_energy_for_interval(ebur128_state* st,
                                          size_t start_frame,
                                          size_t frames) {
  double sum = 0.0;
  ebur128_for_each_energy_chunk(st, &sum, start_frame, frames,
                                ebur128_energy_for_interval_chunk);
  return sum;
}

static int ebur128_calc_gating_block(ebur128_state* st,
                                     size_t frames,
                                     double* optional_output) {
  const size_t audio_data_frames = st->d->audio_data_frames;
  size_t end_frame;
  size_t start_frame;
  double sum;

  assert(frames <= audio_data_frames);

  end_frame = st->d->audio_data_frame_index;
  if (frames > end_frame) {
    start_frame = audio_data_frames - (frames - end_frame);
  } else {
    start_frame = end_frame - frames;
  }

  sum = ebur128_energy_for_interval(st, start_frame, frames);
  sum /= (double) frames;

  if (optional_output) {
    *optional_output = sum;
    return EBUR128_SUCCESS;
  }

  if (sum >= st->d->gate_energy_threshold) {
    struct ebur128_dq_entry* block;
    if (st->d->block_list_size == st->d->block_list_max) {
      block = STAILQ_FIRST(&st->d->block_list);
      STAILQ_REMOVE_HEAD(&st->d->block_list, entries);
    } else {
      block =
          (struct ebur128_dq_entry*) malloc(sizeof(struct ebur128_dq_entry));
      if (!block) {
        return EBUR128_ERROR_NOMEM;
      }
      st->d->block_list_size++;
    }
    block->z = sum;
    STAILQ_INSERT_TAIL(&st->d->block_list, block, entries);
  }

  return EBUR128_SUCCESS;
}

int ebur128_set_channel(ebur128_state* st,
                        unsigned int channel_number,
                        int value) {
  if (channel_number >= st->channels) {
    return EBUR128_ERROR_INVALID_CHANNEL_INDEX;
  }
  if (value != EBUR128_UNUSED && value != EBUR128_LEFT &&
      value != EBUR128_RIGHT) {
    return EBUR128_ERROR_INVALID_CHANNEL_INDEX;
  }
  if (st->d->channel_map[channel_number] == value) {
    return EBUR128_SUCCESS;
  }
  st->d->channel_map[channel_number] = value;
  ebur128_invalidate_all_energy_cache(st);
  return EBUR128_SUCCESS;
}

static EBUR128_FORCE_INLINE int
ebur128_add_frames_impl(ebur128_state* st,
                        const void* src,
                        const void* (*filter)(ebur128_state* st,
                                              const void* src,
                                              unsigned long frames_to_feed),
                        size_t frames) {
  unsigned int c = 0;
  for (c = 0; c < st->channels; c++) {
    st->d->prev_sample_peak[c] = 0.0;
  }
  while (frames > 0) {
    if (frames >= st->d->needed_frames) {
      unsigned long frames_to_feed = st->d->needed_frames;

      /* 100ms are needed for all blocks besides the first one */
      st->d->needed_frames = st->d->frames_in_100ms;

      src = filter(st, src, frames_to_feed);
      frames -= frames_to_feed;

      st->d->audio_data_frame_index += frames_to_feed;
      /* reset audio_data_frame_index when buffer full */
      if (st->d->audio_data_frame_index == st->d->audio_data_frames) {
        st->d->audio_data_frame_index = 0;
      }

      /* calculate the new gating block */
      if ((st->mode & EBUR128_MODE_I) == EBUR128_MODE_I) {
        if (ebur128_calc_gating_block(st, st->d->frames_in_100ms * 4, NULL)) {
          return EBUR128_ERROR_NOMEM;
        }
      }
    } else {
      unsigned long frames_to_feed = (unsigned long) frames;
      st->d->needed_frames -= frames_to_feed;
      (void) filter(st, src, frames_to_feed);
      frames = 0;
      st->d->audio_data_frame_index += frames_to_feed;
      assert(st->d->audio_data_frame_index != st->d->audio_data_frames);
    }
  }
  for (c = 0; c < st->channels; c++) {
    if (st->d->prev_sample_peak[c] > st->d->sample_peak[c]) {
      st->d->sample_peak[c] = st->d->prev_sample_peak[c];
    }
  }
  return EBUR128_SUCCESS;
}

static const void* ebur128_add_frames_filter_float(
    ebur128_state* st, const void* src_arg, unsigned long frames_to_feed) {
  const float* src = (const float*) src_arg;
  ebur128_filter_float(st, src, frames_to_feed);
  return src + frames_to_feed * st->channels;
}

int ebur128_add_frames_float(ebur128_state* st,
                             const float* src,
                             size_t frames) {
  return ebur128_add_frames_impl(st, src, ebur128_add_frames_filter_float,
                                 frames);
}

static void ebur128_calc_relative_threshold(ebur128_state* st,
                                           size_t* above_thresh_counter,
                                           double* relative_threshold) {
  struct ebur128_dq_entry* it;

  STAILQ_FOREACH(it, &st->d->block_list, entries) {
    ++*above_thresh_counter;
    *relative_threshold += it->z;
  }
}

int ebur128_loudness_global(ebur128_state* st, double* out) {
  struct ebur128_dq_entry* it;
  double gated_loudness = 0.0;
  double relative_threshold = 0.0;
  size_t above_thresh_counter = 0;

  if ((st->mode & EBUR128_MODE_I) != EBUR128_MODE_I) {
    return EBUR128_ERROR_INVALID_MODE;
  }

  ebur128_calc_relative_threshold(st, &above_thresh_counter,
                                  &relative_threshold);
  if (!above_thresh_counter) {
    *out = -HUGE_VAL;
    return EBUR128_SUCCESS;
  }

  relative_threshold /= (double) above_thresh_counter;
  relative_threshold *= pow(10.0, -10.0 / 10.0);

  above_thresh_counter = 0;
  STAILQ_FOREACH(it, &st->d->block_list, entries) {
    if (it->z >= relative_threshold) {
      ++above_thresh_counter;
      gated_loudness += it->z;
    }
  }
  /* I think is unreachable, but still leave it in as a defensive check. */
  /* LCOV_EXCL_START */
  if (!above_thresh_counter) {
    *out = -HUGE_VAL;
    return EBUR128_SUCCESS;
  }
  /* LCOV_EXCL_STOP */
  gated_loudness /= (double) above_thresh_counter;
  *out = ebur128_energy_to_loudness(gated_loudness);
  return EBUR128_SUCCESS;
}

int ebur128_sample_peak(ebur128_state* st,
                        unsigned int channel_number,
                        double* out) {
  if ((st->mode & EBUR128_MODE_SAMPLE_PEAK) != EBUR128_MODE_SAMPLE_PEAK) {
    return EBUR128_ERROR_INVALID_MODE;
  }

  if (channel_number >= st->channels) {
    return EBUR128_ERROR_INVALID_CHANNEL_INDEX;
  }

  *out = st->d->sample_peak[channel_number];
  return EBUR128_SUCCESS;
}
