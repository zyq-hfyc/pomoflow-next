#!/bin/bash
# PomoFlow PG 每日备份(手册 §9,systemd 生产形态):保留 7 天。
# 用法:cp /opt/pomoflow-next/deploy/backup.sh /opt/pomoflow/backup.sh
#      chmod 700 /opt/pomoflow/backup.sh
# cron:cp /opt/pomoflow-next/deploy/cron.d/pomoflow-backup /etc/cron.d/
# 注:services/sync-server/deploy/backup.sh 是已退役 docker 形态的旧脚本
# (读 POSTGRES_PASSWORD、pg_dump -Fc),生产用本文件,勿混用。
set -euo pipefail
OUT=/opt/pomoflow/backups/pomoflow-$(date +%F).sql.gz
sudo -u postgres pg_dump pomoflow | gzip > "$OUT"
find /opt/pomoflow/backups -name 'pomoflow-*.sql.gz' -mtime +7 -delete
