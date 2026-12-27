#include "WBMetrics.h"
#include <string.h>

void WBReset(WBMetrics *m) {
    memset(m, 0, sizeof(*m));
    m->firstFootprint = m->lastFootprint = m->peakFootprint = -1;
    m->minimumAvailable = -1;
    m->firstThermal = m->lastThermal = m->peakThermal = -1;
    m->firstCpu = m->lastCpu = -1;
    m->peakCpuPercent = -1;
}

void WBAdd(WBMetrics *m, WBSample s, bool continuous) {
    if (m->count == 0) {
        m->firstTime = s.elapsed;
        m->firstCpu = s.cpuSeconds;
    } else if (!continuous) {
        m->gaps++;
    } else if (s.cpuSeconds >= 0 && m->previous.cpuSeconds >= 0 &&
               s.cpuSeconds >= m->previous.cpuSeconds &&
               s.elapsed > m->previous.elapsed) {
        const double dt = s.elapsed - m->previous.elapsed;
        const double dcpu = s.cpuSeconds - m->previous.cpuSeconds;
        // Avoid reporting misleading peaks from adjacent phase/lifecycle
        // snapshots closer than the normal 500 ms cadence.
        if (dt >= 0.1) {
            const double percent = 100.0 * dcpu / dt;
            if (percent > m->peakCpuPercent) m->peakCpuPercent = percent;
            m->cpuIntervals++;
        }
        m->measuredWallSeconds += dt;
        m->measuredCpuSeconds += dcpu;
    }
    m->lastTime = s.elapsed;
    m->lastCpu = s.cpuSeconds;
    m->lastFootprint = s.footprint;
    m->lastThermal = s.thermal;
    if (s.footprint >= 0) {
        if (m->memoryCount == 0) m->firstFootprint = s.footprint;
        if (s.footprint > m->peakFootprint) m->peakFootprint = s.footprint;
        m->memoryCount++;
    }
    if (s.available >= 0) {
        if (m->minimumAvailable < 0 || s.available < m->minimumAvailable)
            m->minimumAvailable = s.available;
        m->availableCount++;
    }
    if (s.thermal >= 0 && s.thermal <= 3) {
        if (m->thermalCount == 0) m->firstThermal = s.thermal;
        if (s.thermal > m->peakThermal) m->peakThermal = s.thermal;
        m->thermalCount++;
    }
    m->previous = s;
    m->count++;
}

double WBAverageCPU(const WBMetrics *m) {
    if (m->measuredWallSeconds <= 0) return -1;
    return 100.0 * m->measuredCpuSeconds / m->measuredWallSeconds;
}

double WBTotalCPU(const WBMetrics *m) {
    if (m->firstCpu < 0 || m->lastCpu < m->firstCpu) return -1;
    return m->lastCpu - m->firstCpu;
}
