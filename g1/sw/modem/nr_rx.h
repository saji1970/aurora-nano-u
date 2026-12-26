// NR cell search and broadcast channel receiver for the G1 modem subsystem.
#pragma once
#include <stdint.h>

typedef struct {
    int      found;         // 1 = MIB decoded with a good CRC
    int      pci;           // physical cell identity, 0..1007
    int      ssb_index;     // 3 bits (Lmax = 8)
    int32_t  cfo_hz;        // carrier frequency offset
    int      sfn;           // system frame number, 0..1023
    int      hrf;           // half frame
    int      scs_common, kssb, dmrs_pos, pdcch_cfg, barred, intra_freq;
    uint32_t sss_best, sss_second;
    uint32_t peaks;         // PSS peaks tried
} nr_cell_t;

// Listen for up to max_samples input samples (7.68 Msps). Returns cell->found.
int nr_find_cell(nr_cell_t *cell, uint32_t max_samples);
