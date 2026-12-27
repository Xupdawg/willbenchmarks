#include "../ios/Classes/WBMetrics.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void close_to(double a, double b) { assert(fabs(a-b) < 0.001); }
int main(void) {
    WBMetrics m;
    WBReset(&m);
    assert(m.peakFootprint == -1 && WBAverageCPU(&m) == -1);
    WBAdd(&m, (WBSample){0, 10, 80, 1000, 0}, true);
    WBAdd(&m, (WBSample){0.5, 11, 720, 360, 1}, true);
    WBAdd(&m, (WBSample){1, 11.5, 95, 900, 0}, true);
    assert(m.count == 3 && m.firstFootprint == 80 && m.lastFootprint == 95);
    assert(m.peakFootprint == 720 && m.minimumAvailable == 360 && m.peakThermal == 1);
    close_to(WBAverageCPU(&m), 150); close_to(m.peakCpuPercent, 200);
    close_to(WBTotalCPU(&m), 1.5);
    // A background gap includes process CPU in total but never contaminates peak/average.
    WBAdd(&m, (WBSample){61, 21.5, 97, 800, 2}, false);
    WBAdd(&m, (WBSample){61.5, 22, 90, 1000, 0}, true);
    assert(m.gaps == 1 && m.peakThermal == 2);
    close_to(WBAverageCPU(&m), 100 * 2.0 / 1.5);
    close_to(WBTotalCPU(&m), 12.0);
    close_to(m.peakCpuPercent, 200);
    // Unsupported metric is unavailable, not fabricated zero; real zero remains valid.
    WBReset(&m);
    WBAdd(&m, (WBSample){0, -1, -1, -1, -1}, true);
    WBAdd(&m, (WBSample){0.5, 3, 100, 0, 0}, true);
    WBAdd(&m, (WBSample){1, 3, -1, -1, -1}, true);
    assert(m.memoryCount == 1 && m.firstFootprint == 100 && m.lastFootprint == -1);
    assert(m.minimumAvailable == 0 && m.peakThermal == 0 && m.thermalCount == 1);
    close_to(WBAverageCPU(&m), 0); assert(WBTotalCPU(&m) == -1);
    // Tiny phase boundary intervals must not appear as CPU peaks.
    WBReset(&m);
    WBAdd(&m, (WBSample){0, 1, 80, 100, 0}, true);
    WBAdd(&m, (WBSample){0.02, 1.08, 81, 100, 0}, true);
    assert(m.cpuIntervals == 0 && m.peakCpuPercent == -1);
    close_to(WBAverageCPU(&m), 400);
    puts("All native aggregation tests passed.");
    return 0;
}
