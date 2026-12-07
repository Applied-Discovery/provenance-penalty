#!/bin/sh
# Rebuild every result from the data: the timing floors, the analysis (about 15 minutes) and the report page.
set -e
cd "$(dirname "$0")"
Rscript analysis/timing_floors.R
Rscript analysis/analysis.R
python3 analysis/build_report.py
