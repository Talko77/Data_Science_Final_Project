#!/bin/bash
# Fetch all land-use parcels (יעודי קרקע, Xplan layer 4) – attributes only – into data/raw/landuse/.
# Re-runnable: skips pages already saved.
set -euo pipefail
cd "$(dirname "$0")/.."
UA="Mozilla/5.0 (Macintosh) TabaTrack-student-project"
URL="https://ags.iplan.gov.il/arcgisiplan/rest/services/PlanningPublic/Xplan/MapServer/4/query"
FIELDS="objectid,pl_number,mp_id,pl_id,num,mavat_code,mavat_name,legal_area,shape_area,station,station_desc"
PAGE=1000
TOTAL=$(curl -s -m 90 -A "$UA" "$URL?where=1%3D1&returnCountOnly=true&f=json" | jq .count)
echo "total parcels: $TOTAL"
for ((off=0; off<TOTAL; off+=PAGE)); do
  out=$(printf "data/raw/landuse/page_%07d.json" $off)
  [[ -s "$out" ]] && continue
  for try in 1 2 3 4 5; do
    if curl -s -m 180 -A "$UA" -G "$URL" \
      --data-urlencode "where=1=1" --data-urlencode "outFields=$FIELDS" \
      --data-urlencode "orderByFields=objectid" --data-urlencode "returnGeometry=false" \
      --data-urlencode "resultOffset=$off" --data-urlencode "resultRecordCount=$PAGE" \
      --data-urlencode "f=json" -o "$out.tmp" \
      && jq -c '[.features[].attributes]' "$out.tmp" > "$out.min" 2>/dev/null; then
      mv "$out.min" "$out"; rm -f "$out.tmp"; break
    fi
    rm -f "$out.min"; echo "retry $off ($try)"; sleep $((try*10))
  done
  [[ -s "$out" ]] || { echo "FAILED at $off"; exit 1; }
  (( off % 50000 == 0 )) && echo "progress $off"
  sleep 0.5
done
echo done
