#ifndef WB_METRICS_H
#define WB_METRICS_H
#include <stdbool.h>
#include <stdint.h>

// Negative values represent unavailable measurements, never zero.
typedef struct {
    double elapsed;
    double cpuSeconds;
    int64_t footprint;
    int64_t available;
    int thermal;
} WBSample;

typedef struct {
    uint64_t count, memoryCount, availableCount, thermalCount, cpuIntervals, gaps;
    int64_t firstFootprint, lastFootprint, peakFootprint, minimumAvailable;
    int firstThermal, lastThermal, peakThermal;
    double firstTime, lastTime, firstCpu, lastCpu;
    double measuredCpuSeconds, measuredWallSeconds, peakCpuPercent;
    WBSample previous;
} WBMetrics;

void WBReset(WBMetrics *m);
void WBAdd(WBMetrics *m, WBSample sample, bool continuous);
double WBAverageCPU(const WBMetrics *m);
double WBTotalCPU(const WBMetrics *m);
#endif
