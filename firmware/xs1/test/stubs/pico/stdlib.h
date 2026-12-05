// Host stand-in for the Pico SDK, for test_card.c
#pragma once
#include <stdint.h>
#include <stdbool.h>
typedef uint64_t absolute_time_t;
extern uint32_t test_ms;
static inline absolute_time_t get_absolute_time(void) { return (uint64_t)test_ms * 1000; }
static inline uint32_t to_ms_since_boot(absolute_time_t t) { return (uint32_t)(t / 1000); }
