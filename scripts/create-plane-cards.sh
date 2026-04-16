#!/usr/bin/env bash
# Create Plane cards for gstack integration work
# Run this when Plane is available: ./scripts/create-plane-cards.sh
#
# Requires: Plane running at localhost:17391
# Cards go in UPMSA project (70089f5b-afb5-45e5-9306-63c8975977dd)
# To get state UUIDs for UPMSA:
#   curl -s "http://localhost:17391/api/v1/workspaces/intrepidpower/projects/70089f5b-afb5-45e5-9306-63c8975977dd/states/" \
#     -H "x-api-key: $PLANE_KEY" | python3 -c "import sys,json;d=json.load(sys.stdin);[print(s['name'],s['id']) for s in d.get('results',[])]"

set -euo pipefail

PLANE_API="http://localhost:17391/api/v1/workspaces/intrepidpower"
PLANE_KEY="plane_api_6112757ac6fe4cacadf5c6a9cf49e9ed"
HEADERS=(-H "x-api-key: $PLANE_KEY" -H "Content-Type: application/json")

# Verify Plane is up
if ! curl -sf --connect-timeout 3 --max-time 8 "${PLANE_API}/projects/" "${HEADERS[@]}" > /dev/null 2>&1; then
  echo "Error: Plane not reachable at $PLANE_API"
  echo "Start Plane: cd ~/plane-app && docker compose up -d"
  exit 1
fi

# Get UPMSA project states
echo "Fetching UPMSA project states..."
STATES=$(curl -sf --max-time 10 \
  "${PLANE_API}/projects/70089f5b-afb5-45e5-9306-63c8975977dd/states/" \
  "${HEADERS[@]}")

TODO_STATE=$(echo "$STATES" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for s in d.get('results',[]):
    if s['name'].lower() in ['todo','to do']:
        print(s['id']); break
" 2>/dev/null)

BACKLOG_STATE=$(echo "$STATES" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for s in d.get('results',[]):
    if s['name'].lower() == 'backlog':
        print(s['id']); break
" 2>/dev/null)

DONE_STATE=$(echo "$STATES" | python3 -c "
import sys,json
d=json.load(sys.stdin)
for s in d.get('results',[]):
    if s['name'].lower() == 'done':
        print(s['id']); break
" 2>/dev/null)

echo "Todo state: $TODO_STATE"
echo "Backlog state: $BACKLOG_STATE"
echo "Done state: $DONE_STATE"

PROJECT_ID="70089f5b-afb5-45e5-9306-63c8975977dd"
ISSUES_URL="${PLANE_API}/projects/${PROJECT_ID}/issues/"

create_issue() {
  local title="$1"
  local description="$2"
  local state="$3"
  local priority="${4:-medium}"

  RESULT=$(curl -sf --max-time 10 -X POST "$ISSUES_URL" \
    "${HEADERS[@]}" \
    -d "$(python3 -c "
import json, sys
print(json.dumps({
    'name': sys.argv[1],
    'description_html': '<p>' + sys.argv[2] + '</p>',
    'state': sys.argv[3],
    'priority': sys.argv[4]
}))
" "$title" "$description" "$state" "$priority")")

  ISSUE_ID=$(echo "$RESULT" | python3 -c "import sys,json; print(json.load(sys.stdin)['id'])" 2>/dev/null)
  echo "Created: $title — $ISSUE_ID"
}

echo ""
echo "Creating gstack integration cards..."

# Card 1: Setup (already done)
create_issue \
  "[gstack] Install & ecosystem wiring" \
  "gstack cloned to CloudDocs/gstack, installed globally at ~/.claude/skills/gstack, symlinked. Playwright/Chromium downloaded. CLAUDE.md updated with IP integration context. .claude/settings.json created with bypassPermissions." \
  "$DONE_STATE" \
  "high"

# Card 2: llama enrichment pipeline
create_issue \
  "[gstack] llama enrichment pipeline — test & validate" \
  "ip-enrichment/enrich script created. llama3.1:8b pulled (4.9GB). Test the pipeline: echo test content | gstack/ip-enrichment/enrich --task classify --project vse. Validate JSON output, test fallback to qwen2.5. Add schema validation for all three project schemas." \
  "$TODO_STATE" \
  "high"

# Card 3: VSE scraper
create_issue \
  "[gstack] VSE scraper — implement & schedule" \
  "Config: scrapers/vse.yaml. Targets: HN, TechCrunch, ProductHunt, YC Companies. Claude orchestrates /browse navigation, llama3.1:8b classifies + extracts signals, output to VSE BullMQ queue (redis://localhost:39201). Cron: every 4 hours. Requires: VSE worker running." \
  "$BACKLOG_STATE" \
  "high"

# Card 4: Global Atlas scraper
create_issue \
  "[gstack] Global Atlas scraper — implement & schedule" \
  "Config: scrapers/global-atlas.yaml. Targets: DatacenterDynamics, DatacenterKnowledge, Reuters, AWS/Azure/GCP blogs. Claude orchestrates /browse, llama3.1:8b extracts facility details, Atlas staged_intel.py validates before DB write. Cron: twice daily (07:00 + 19:00 AEST)." \
  "$BACKLOG_STATE" \
  "high"

# Card 5: Connexus scraper
create_issue \
  "[gstack] Connexus scraper — implement & schedule" \
  "Config: scrapers/connexus.yaml. Requires authenticated LinkedIn session (run /setup-browser-cookies first). Scrapes active contacts from CRM, enriches with LinkedIn + company news via llama3.1:8b. Rate-limited: 8s delay, 50 profiles/run. Cron: daily 06:30 AEST." \
  "$BACKLOG_STATE" \
  "medium"

# Card 6: Cron setup
create_issue \
  "[gstack] macOS cron/launchd setup for all three scrapers" \
  "Set up macOS launchd plists (or crontab entries) for: VSE (*/4h), Global Atlas (2x daily), Connexus (daily 06:30 AEST). Each job invokes: claude -p 'Load gstack. Run the [project] scraper using scrapers/[project].yaml config.' Requires Claude Code CLI in PATH." \
  "$BACKLOG_STATE" \
  "medium"

# Card 7: LinkedIn cookie auth
create_issue \
  "[gstack] LinkedIn auth setup for Connexus scraper" \
  "Run /setup-browser-cookies in a Claude Code session to import LinkedIn cookies into gstack browser. Test authenticated LinkedIn profile scraping. Verify session persistence across scraper runs. Document refresh schedule (LinkedIn sessions ~30 days)." \
  "$BACKLOG_STATE" \
  "medium"

echo ""
echo "Done. All cards created in UPMSA project."
