#!/usr/bin/env bash
set -euo pipefail

BATCH_DATE="${1:?usage: ./run_batch.sh YYYY-MM-DD [sample_data|sample_data/bad]}"
SOURCE_DIR="${2:-sample_data}"
RUN_ID="batch_${BATCH_DATE}_$(date +%Y%m%dT%H%M%S)"

docker compose exec -T scheduler airflow dags unpause shop_pipeline >/dev/null
docker compose exec -T scheduler airflow dags trigger shop_pipeline \
  --run-id "$RUN_ID" \
  --conf "{\"batch_date\": \"${BATCH_DATE}\", \"source_dir\": \"${SOURCE_DIR}\"}" >/dev/null
echo "triggered $RUN_ID"

while true; do
  STATE=$(docker compose exec -T scheduler airflow dags list-runs shop_pipeline -o json 2>/dev/null \
    | python3 -c "import json,sys; print(next((r['state'] for r in json.load(sys.stdin) if r['run_id'] == '$RUN_ID'), ''))")
  case "$STATE" in
    success|failed) break ;;
  esac
  sleep 5
done

echo "$RUN_ID: $STATE"
docker compose exec -T scheduler airflow tasks states-for-dag-run shop_pipeline "$RUN_ID" -o json 2>/dev/null \
  | python3 -c "import json,sys; [print(f\"  {t['task_id']}: {t['state']}\") for t in json.load(sys.stdin)]" || true
[ "$STATE" = success ]
