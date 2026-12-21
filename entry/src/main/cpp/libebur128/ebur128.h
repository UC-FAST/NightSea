/* See COPYING file for copyright and license details. */

/*
 * Trimmed from libebur128 1.2.6 for NightSea.
 * Retained: integrated loudness (EBUR128_MODE_I) and sample peak
 * (EBUR128_MODE_SAMPLE_PEAK) for mono/stereo float PCM input only.
 */

#ifndef EBUR128_H_
#define EBUR128_H_

#ifdef __cplusplus
extern "C" {
#endif

#define EBUR128_VERSION_MAJOR 1
#define EBUR128_VERSION_MINOR 2
#define EBUR128_VERSION_PATCH 6

#include <stddef.h> /* for size_t */

/** \enum channel
 *  Supported channel map values.
 */
enum channel {
  EBUR128_UNUSED = 0, /**< unused channel */
  EBUR128_LEFT = 1,   /**<           */
  EBUR128_RIGHT = 2   /**<           */
};

/** \enum error
 *  Error return values.
 */
enum error {
  EBUR128_SUCCESS = 0,
  EBUR128_ERROR_NOMEM,
  EBUR128_ERROR_INVALID_MODE,
  EBUR128_ERROR_INVALID_CHANNEL_INDEX,
  EBUR128_ERROR_NO_CHANGE
};

/** \enum mode
 *  Use these values in ebur128_init (or'ed).
 */
enum mode {
  EBUR128_MODE_M = (1 << 0),
  /** can call ebur128_loudness_global */
  EBUR128_MODE_I = (1 << 2) | EBUR128_MODE_M,
  /** can call ebur128_sample_peak */
  EBUR128_MODE_SAMPLE_PEAK = (1 << 4) | EBUR128_MODE_M
};

/** forward declaration of ebur128_state_internal */
struct ebur128_state_internal;

/** \brief Contains information about the state of a loudness measurement.
 *
 *  You should not need to modify this struct directly.
 */
typedef struct {
  int mode;                         /**< The current mode. */
  unsigned int channels;            /**< The number of channels. */
  unsigned long samplerate;         /**< The sample rate. */
  struct ebur128_state_internal* d; /**< Internal state. */
} ebur128_state;

/** \brief Initialize library state.
 *
 *  @param channels the number of channels (1 or 2).
 *  @param samplerate the sample rate.
 *  @param mode EBUR128_MODE_I and/or EBUR128_MODE_SAMPLE_PEAK.
 *  @return an initialized library state, or NULL on error.
 */
ebur128_state*
ebur128_init(unsigned int channels, unsigned long samplerate, int mode);

/** \brief Destroy library state. */
void ebur128_destroy(ebur128_state** st);

/** \brief Set channel map. Supports EBUR128_UNUSED, EBUR128_LEFT, EBUR128_RIGHT. */
int ebur128_set_channel(ebur128_state* st,
                        unsigned int channel_number,
                        int value);

/** \brief Add float frames (interleaved by channel). */
int ebur128_add_frames_float(ebur128_state* st,
                             const float* src,
                             size_t frames);

/** \brief Get integrated loudness in LUFS. */
int ebur128_loudness_global(ebur128_state* st, double* out);

/** \brief Get maximum sample peak for a channel. */
int ebur128_sample_peak(ebur128_state* st,
                        unsigned int channel_number,
                        double* out);

#ifdef __cplusplus
}
#endif

#endif
