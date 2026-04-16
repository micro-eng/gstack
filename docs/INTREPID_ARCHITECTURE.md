# Intrepid Power — gstack Integration Architecture

## Overview

gstack is the unified scraping and enrichment platform for three Intrepid Power intelligence products. It provides the browser infrastructure (`/browse` → Playwright/Chromium) and workflow skills. The execution model is strict:

**Claude = orchestration only. llama (via ollama) = all NLP, classification, enrichment, and inference work.**

No Claude inference cycles are spent on data processing. Claude navigates, schedules, routes, and decides what to do with llama's output. Llama reads the raw content and produces structured intelligence.

---

## Execution Model

```
┌─────────────────────────────────────────────────────────────────────┐
│  Claude Code (gstack orchestration layer)                           │
│  • Decides WHAT to scrape and WHEN                                  │
│  • Navigates browser via $B commands                                │
│  • Routes raw content to llama                                      │
│  • Reads llama output, decides next action                          │
│  • Writes structured results to project DBs                         │
└──────────────┬──────────────────────────────────────────────────────┘
               │  raw HTML / text (via stdin or file)
               ▼
┌─────────────────────────────────────────────────────────────────────┐
│  ip-enrichment/enrich  (shell script → ollama REST API)             │
│  localhost:11434                                                     │
│                                                                     │
│  Models:                                                            │
│  • llama3.1:8b  — fast enrichment, classification, extraction      │
│  • llama3.1:70b — deep analysis, complex reasoning (if available)  │
│  • qwen2.5      — fallback, currently installed                     │
│                                                                     │
│  Tasks:                                                             │
│  • classify   — tag content type / relevance score                 │
│  • extract    — pull structured fields from raw text               │
│  • score      — signal strength / confidence scoring               │
│  • summarize  — compress long content to key facts                 │
│  • enrich     — combine classify + extract + score in one call     │
└──────────────┬──────────────────────────────────────────────────────┘
               │  JSON output
               ▼
┌─────────────────────────────────────────────────────────────────────┐
│  Project databases (PostgreSQL / Supabase)                          │
│  • VSE: PostgreSQL at port 39200                                    │
│  • Global Atlas: PostgreSQL (see atlas repo)                        │
│  • Connexus: PostgreSQL/Supabase                                    │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Three Intelligence Products

### 1. Venture Signal Engine (VSE)

**Repo:** `~/Library/Mobile Documents/com~apple~CloudDocs/Venture Signal Engine`
**Purpose:** Scan venture/startup signals — new rounds, YC batches, product launches, talent moves, market shifts.

**Scraper targets:**
- YCombinator news + batches
- TechCrunch / The Information headlines
- ProductHunt daily launches
- LinkedIn company pages (funding announcements)
- Crunchbase public pages
- X/Twitter #ycombinator, #startups search results

**Enrichment pipeline:**
1. `/browse` navigates and extracts raw article/post content
2. `llama extract --task classify` → `{relevant: bool, category: "funding|launch|talent|market", confidence: 0-1}`
3. `llama extract --task extract` → `{company, stage, amount, investors[], date, summary}`
4. `llama extract --task score` → signal_strength score + reasoning
5. Claude writes to VSE `signals` table via drizzle/psql

**Cron schedule:** Every 4 hours (06:00, 10:00, 14:00, 18:00, 22:00 AEST)

---

### 2. Global Atlas (Data Centre / Energy Infrastructure)

**Repo:** `~/Library/Mobile Documents/com~apple~CloudDocs/Global Data Centre Energy`
**Purpose:** Track AI and hyperscale data centre announcements, energy infrastructure moves, GPU facility buildouts worldwide.

**Scraper targets:**
- DatacenterDynamics, DatacenterKnowledge
- Reuters / Bloomberg energy/tech sections (public)
- Government planning portals (AU, UK, IE, SG) for DA/PA filings
- LinkedIn company pages: hyperscalers, energy utilities
- X/Twitter: industry accounts
- Company IR pages: AWS, Azure, Google, Meta infra announcements

**Enrichment pipeline:**
1. `/browse` scrapes raw content
2. `llama extract --task classify` → `{relevant: bool, facility_type, region, confidence}`
3. `llama extract --task extract` → `{facility_name, operator, location, capacity_mw, energy_source, status, announcement_date}`
4. `llama extract --task enrich` → cross-reference against existing Atlas records, flag duplicates
5. Atlas `staged_intel` validator runs `shared/staged_intel.py` (from Atlas repo)
6. Claude writes validated payloads to Atlas DB

**Cron schedule:** Twice daily (07:00, 19:00 AEST)

---

### 3. Connexus (Client Engagement Engine)

**Repo:** `~/Library/Mobile Documents/com~apple~CloudDocs/Connexus - Client Engagement Engine`
**Purpose:** Enrich CRM data for client engagement — contact updates, company news, relationship signals, trigger events for outreach.

**Scraper targets:**
- LinkedIn profiles and company pages (authenticated session)
- Company websites / news pages
- ASX announcements (for AU public companies)
- Google News for client company names
- Government tender portals

**Enrichment pipeline:**
1. `/browse` uses imported LinkedIn cookies (via `/setup-browser-cookies`)
2. Scrapes contact profiles → company news → recent posts
3. `llama extract --task enrich` → `{contact_updates, company_news[], triggers[], engagement_score}`
4. `llama extract --task score` → prioritize by engagement opportunity
5. Claude writes enriched records to Connexus DB / CRM

**Cron schedule:** Daily at 06:30 AEST

---

## File Layout

```
gstack/
├── ip-enrichment/
│   ├── enrich              # Main llama enrichment CLI
│   ├── prompts/
│   │   ├── classify.txt    # System prompt for classification
│   │   ├── extract.txt     # System prompt for extraction
│   │   ├── score.txt       # System prompt for scoring
│   │   └── summarize.txt   # System prompt for summarization
│   └── schemas/
│       ├── vse-signal.json         # JSON schema for VSE signals
│       ├── atlas-facility.json     # JSON schema for Atlas facilities
│       └── connexus-contact.json   # JSON schema for Connexus contacts
├── scrapers/
│   ├── vse.yaml            # VSE scraper config
│   ├── global-atlas.yaml   # Global Atlas scraper config
│   └── connexus.yaml       # Connexus scraper config
└── docs/
    └── INTREPID_ARCHITECTURE.md  # This file
```

---

## Ollama Configuration

Models currently installed on this machine:
- `command-a:111b` — 67 GB (CoAI model)
- `qwen2.5:latest` — 4.7 GB
- `gemma4:latest` — 9.6 GB
- `llama3.1:8b` — pulling (fast enrichment — PRIMARY)

**Model routing:**
| Task | Model | Reason |
|------|-------|--------|
| classify | llama3.1:8b | Fast, binary decisions |
| extract | llama3.1:8b | Structured extraction, proven |
| score | llama3.1:8b | Numerical scoring, fast |
| summarize | llama3.1:8b | Compression tasks |
| deep-enrich | qwen2.5 | Fallback when llama3.1 not available |

**Ollama API endpoint:** `http://localhost:11434`

Run `ollama serve` to start if not running. The `ip-enrichment/enrich` script checks for the server and exits with a clear error if offline.

---

## Orchestration Rules

Claude Code sessions working on these scrapers MUST follow:

1. **Never use Claude for content inference.** Any task that reads scraped text and produces structured output goes through `ip-enrichment/enrich`, not a Claude tool call.

2. **Claude navigates, llama reads.** Claude uses `$B` commands to navigate the browser. Claude does NOT analyze the page content itself — it passes `$B text` or `$B html` output to llama.

3. **One ollama call per enrichment unit.** Batch content when possible. Don't make one ollama call per sentence.

4. **Fail gracefully.** If ollama is offline, log the raw content to `~/.gstack/scrapers/<project>/queue/` and process on next run. Never discard raw content.

5. **Schema validation.** All llama output is validated against the JSON schemas in `ip-enrichment/schemas/` before DB writes.

---

## Ecosystem Relationships

```
gstack (scraper + enrichment platform)
    │
    ├── feeds → VSE (apps/worker BullMQ queue → signals table)
    ├── feeds → Global Atlas (staged_intel.py → Atlas DB)
    └── feeds → Connexus (connexus-app API → CRM)

Sibling repos:
    ├── Venture Signal Engine/    port 39100 (web), 39200 (pg), 39201 (redis)
    ├── Global Data Centre Energy/
    ├── Connexus - Client Engagement Engine/
    ├── Project Hive 2.0/         (separate product)
    ├── Open Energy/              (energy procurement)
    ├── Https-::www.Intrepidpower.io/ (website, Next.js/Sanity)
    └── Archon/                   (agent swarm builder)
```

---

## Setup Steps for New Machine

```bash
# 1. Install gstack
git clone https://github.com/garrytan/gstack.git ~/.claude/skills/gstack
cd ~/.claude/skills/gstack && ./setup --no-prefix

# 2. Verify ollama + pull models
which ollama || brew install ollama
ollama pull llama3.1:8b

# 3. Start ollama server (if not running as service)
ollama serve &

# 4. Verify enrichment works
echo "Apple raised a $2B round" | gstack/ip-enrichment/enrich --task classify --project vse

# 5. Set up browser cookies for authenticated scraping
# In a Claude Code session: /setup-browser-cookies
```
