// Host stand-in for the Pico SDK, for test_card.c
#pragma once
#include <stdbool.h>
#include <time.h>
bool aon_timer_is_running(void);
bool aon_timer_set_time(const struct timespec *ts);
bool aon_timer_start(const struct timespec *ts);
