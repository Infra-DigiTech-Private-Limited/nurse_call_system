#!/bin/bash
USED=$(df / | awk 'NR==2 {gsub("%",""); print $5}')
if [ "$USED" -ge 85 ]; then
  truncate -s 0 /var/log/syslog /var/log/daemon.log
  logger "diskcheck: / was ${USED}% full, logs cleared"
fi
