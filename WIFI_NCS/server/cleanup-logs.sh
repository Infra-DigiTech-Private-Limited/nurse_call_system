#!/usr/bin/env bash
# Delete log files older than 2 months in the log folder.

LOG_DIR="/home/digitech/WIFI_NCS/server/logs"

# -mtime +60  → last modified more than 60 days ago (~2 months)
# -type f     → only regular files, not directories
find "$LOG_DIR" -type f -name '*.log' -mtime +60 -delete