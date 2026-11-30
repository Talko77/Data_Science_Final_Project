#!/bin/bash
# Fetch all online plans (קווים כחולים) from the iplan Xplan ArcGIS service.
# Saves one JSON page per 1000 records under data/raw/plans/. Re-runnable: skips pages already saved.
set -euo pipefail
cd "$(dirname "$0")/.."
UA="Mozilla/5.0 (Macintosh) TabaTrack-student-project"
URL="https://ags.iplan.gov.il/arcgisiplan/rest/services/PlanningPublic/Xplan/MapServer/1/query"
PAGE=1000
TOTAL=$(curl -s -m 60 -A "$UA" "$URL?where=1%3D1&returnCountOnly=true&f=json" | jq .count)
echo "total plans: $TOTAL"
for ((off=0; off<TOTAL; off+=PAGE)); do
  out=$(printf "data/raw/plans/page_%06d.json" $off)
  [[ -s "$out" ]] && jq -e '.features' "$out" >/dev/null 2>&1 && continue
  for try in 1 2 3 4; do
    if curl -s -m 180 -A "$UA" -G "$URL" \
      --data-urlencode "where=1=1" --data-urlencode "outFields=*" \
      --data-urlencode "orderByFields=objectid" \
      --data-urlencode "resultOffset=$off" --data-urlencode "resultRecordCount=$PAGE" \
      --data-urlencode "returnGeometry=true" --data-urlencode "maxAllowableOffset=50" \
      --data-urlencode "geometryPrecision=0" --data-urlencode "f=json" -o "$out.tmp" \
      && jq -e '.features' "$out.tmp" >/dev/null 2>&1; then
      mv "$out.tmp" "$out"; echo "ok $off ($(jq '.features|length' "$out"))"; break
    fi
    echo "retry $off ($try)"; sleep $((try*10))
  done
  sleep 1
done
echo done
