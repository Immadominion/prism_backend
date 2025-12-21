# Prism Backend

**Time-series polling service and REST API for Xandeum pNode analytics**

Backend for Orbit dashboard. Polls pNode network every 60 seconds, stores historical snapshots in PostgreSQL, calculates uptime scores, resolves geolocation, and serves REST API + AI proxy.

**Live API:** [prism-backend-dovs.onrender.com](https://prism-backend-dovs.onrender.com)

---

## Architecture

```
                    ┌─────────────────┐
                    │  Xandeum pNode  │
                    │   Network       │
                    │ (173.212.203... │
                    └────────┬────────┘
                             │ pRPC calls every 60s
                             ▼
┌────────────────────────────────────────────────────────┐
│                    PRISM BACKEND                       │
│                                                        │
│  ┌──────────────┐      ┌──────────────┐              │
│  │ PNodeClient  │────▶ │ PollingService│              │
│  │  (pRPC)      │      │  (Scheduler)   │              │
│  └──────────────┘      └───────┬────────┘              │
│                                │                       │
│                                ▼                       │
│  ┌──────────────┐      ┌──────────────┐              │
│  │ Geolocation  │◀───▶ │  PostgreSQL  │              │
│  │   Service    │      │  (Time-series│              │
│  │ (ip-api.com) │      │   snapshots) │              │
│  └──────────────┘      └──────┬───────┘              │
│                                │                       │
│                                ▼                       │
│  ┌──────────────────────────────────────────────┐    │
│  │           Dart Frog Routes                   │    │
│  │  /api/nodes       - List all nodes           │    │
│  │  /api/nodes/:key  - Node details + history   │    │
│  │  /api/stats       - Network aggregates       │    │
│  │  /api/ai          - Claude/Gemini proxy      │    │
│  └───────────────────────┬──────────────────────┘    │
└──────────────────────────┼───────────────────────────┘
                           │ HTTP/REST
                           ▼
                 ┌────────────────┐
                 │ Orbit Frontend │
                 │ (Flutter Web)  │
                 └────────────────┘
```

### Data Flow

1. **Polling (every 60s)**
   - `PNodeClient` calls `get-pods-with-stats` on public pNode
   - Returns ~231 nodes with storage, uptime, version
   - `PollingService` triggers geolocation lookups (10 IPs/batch, 1s delay)
   - Saves snapshot to `pnode_snapshots` table

2. **Geolocation (async)**
   - Extracts IP from node address
   - Checks cache (database + in-memory)
   - Queries ip-api.com for country/city/ISP
   - Rate-limited to avoid quota (45 req/min)

3. **API Requests**
   - Frontend queries `/api/nodes` or `/api/stats`
   - Backend aggregates latest snapshot + historical data
   - Calculates uptime score (% of snapshots online in 7 days)
   - Returns JSON with geolocation enriched

4. **AI Proxy**
   - Frontend sends natural language query + context
   - Backend tries Claude Haiku first (500 tokens, $0.25/1M)
   - Falls back to Gemini Flash (600 tokens, free tier)
   - Avoids CORS, protects API keys

---

## Why We Built This

**Problem:** pNode RPC only returns current state. No history, no uptime tracking, no trends.

**Solution:** Backend polling service that:

- Snapshots network every 60s (minimal storage: ~60MB/month)
- Calculates 7-day uptime scores (% online)
- Resolves geolocation for geographic map
- Aggregates network statistics
- Provides REST API for frontend

**Alternative approaches (competitors):**

- **Recursive network crawling** - Heavy bandwidth, duplicates data
- **Client-side polling** - No historical data, rate limits hit users
- **No backend** - Can't show trends or uptime scores

**Our edge:** Time-series PostgreSQL + smart caching + AI proxy in one service.

---

## Tech Stack

- **Dart Frog 2.0+** - Minimalist HTTP server framework
- **PostgreSQL 17** - Time-series database
- **postgres** - Dart PostgreSQL client
- **http** - HTTP requests to pNode network
- **dotenv** - Environment variable management
- **anthropic_sdk_dart** - Claude API client
- **google_generative_ai** - Gemini API client

---

## Quick Start

### Prerequisites

- Dart SDK 3.0+
- PostgreSQL 17 (local or cloud)
- Dart Frog CLI (`dart pub global activate dart_frog_cli`)

### Run Locally

```bash
# Clone repo
cd prism_backend

# Install dependencies
dart pub get

# Configure environment
cp .env.example .env
# Edit .env with your database credentials and API keys

# Start PostgreSQL (if local)
postgres -D /usr/local/var/postgres

# Run server
dart_frog dev
# Server runs on http://localhost:8080
```

### Database Setup

```sql
-- Connect to PostgreSQL
psql -U postgres

-- Create database
CREATE DATABASE prism;
\c prism;

-- Tables are created automatically by middleware on first run
```

**Schema** (auto-created):

- `pnode_snapshots` - Historical node data (timestamp, pubkey, storage, uptime)
- `geolocation_cache` - IP → location mapping (avoids redundant API calls)

---

## Environment Variables

Create `.env` file:

```env
# Database (local)
DB_HOST=localhost
DB_PORT=5432
DB_NAME=prism
DB_USER=postgres
DB_PASSWORD=your_password

# Or use DATABASE_URL (production - Render/Fly.io)
DATABASE_URL=postgresql://user:pass@host:5432/dbname

# Polling interval
POLL_INTERVAL_SECONDS=60

# AI API Keys (optional - for /api/ai endpoint)
CLAUDE_API_KEY=sk-ant-api03-...
GEMINI_API_KEY=AIzaSyC...
```

**Production note:** Render/Fly.io inject `DATABASE_URL` automatically. Set AI keys via dashboard secrets.

---

## API Endpoints

### GET /health

Health check endpoint.

**Response:**

```json
{
  "status": "healthy",
  "timestamp": "2025-12-21T10:30:00Z"
}
```

---

### GET /api/nodes

List all pNodes with latest metrics.

**Query params:**

- `limit` (optional) - Max nodes to return (default: all)

**Response:**

```json
{
  "nodes": [
    {
      "pubkey": "5iZ7...",
      "address": "173.212.203.145:6000",
      "isPublic": true,
      "storageCommitted": 107374182400,
      "storageUsed": 42949672960,
      "storageUsagePercent": 40.0,
      "uptime": 3600,
      "uptimeScore": 98.5,
      "version": "1.0.22",
      "lastSeen": "2025-12-21T10:25:00Z",
      "country": "France",
      "city": "Lauterbourg",
      "isp": "Contabo GmbH"
    }
  ],
  "total": 231,
  "timestamp": "2025-12-21T10:30:00Z"
}
```

---

### GET /api/nodes/:pubkey

Node details with 7-day historical data.

**Response:**

```json
{
  "node": { /* same as /api/nodes */ },
  "history": [
    {
      "timestamp": "2025-12-20T10:30:00Z",
      "storageUsed": 42000000000,
      "uptime": 3500,
      "online": true
    }
  ]
}
```

---

### GET /api/stats

Network-wide statistics.

**Response:**

```json
{
  "totalNodes": 231,
  "activeNodes": 220,
  "publicNodes": 48,
  "totalStorageCommitted": 24796416409600,
  "totalStorageUsed": 9918566563840,
  "networkHealthScore": 95.2,
  "averageUptime": 3542,
  "timestamp": "2025-12-21T10:30:00Z"
}
```

---

### GET /api/stats/versions

Software version distribution.

**Response:**

```json
{
  "versions": {
    "1.0.22": 180,
    "1.0.21": 45,
    "1.0.20": 6
  }
}
```

---

### POST /api/ai

AI assistant proxy (Claude + Gemini fallback).

**Request:**

```json
{
  "query": "Which country has the most nodes?",
  "context": "Total nodes: 231\nTop countries: France: 120, USA: 50..."
}
```

**Response:**

```json
{
  "response": "France dominates the network with 120 nodes (52% of total)..."
}
```

**Error codes:**

- `429` - Rate limit hit (Gemini free tier)
- `503` - No API keys configured or both models failed

---

## Deployment

### Render (Current Production)

```bash
# Install Render CLI
npm install -g render-cli

# Set secrets (via dashboard or CLI)
render env:set prism-backend CLAUDE_API_KEY=sk-ant-...
render env:set prism-backend GEMINI_API_KEY=AIzaSyC...

# Deploy (auto-deploys on git push)
git push origin main
```

**render.yaml** configures:

- Docker runtime
- PostgreSQL database
- Health check `/health`
- Auto-deploy on push

---

### Fly.io (Backup/Secondary)

```bash
# Install Fly CLI
curl -L https://fly.io/install.sh | sh

# Login
flyctl auth login

# Set secrets
flyctl secrets set CLAUDE_API_KEY=sk-ant-...
flyctl secrets set GEMINI_API_KEY=AIzaSyC...

# Deploy
flyctl deploy
```

**fly.toml** configures similar to Render.

---

## Development

### Project Structure

```
prism_backend/
├── lib/
│   ├── models/          # PNode data model
│   └── services/
│       ├── pnode_client.dart       # pRPC calls
│       ├── polling_service.dart    # 60s scheduler
│       ├── geolocation_service.dart# IP → location
│       └── database.dart           # PostgreSQL client
├── routes/
│   ├── _middleware.dart # Database init, CORS
│   ├── health.dart      # Health check
│   ├── index.dart       # API index
│   └── api/
│       ├── ai.dart              # AI proxy
│       ├── nodes/
│       │   ├── index.dart       # List nodes
│       │   └── [pubkey].dart    # Node details
│       └── stats/
│           ├── index.dart       # Network stats
│           └── versions.dart    # Version distribution
└── test/                # Unit tests
```

### Key Services

**PNodeClient** (`lib/services/pnode_client.dart`)

- Calls `POST http://<pnode-ip>:6000/rpc` with method `get-pods-with-stats`
- Parses JSON response into `PNode` models
- Tries multiple public endpoints if first fails

**PollingService** (`lib/services/polling_service.dart`)

- Runs on 60s interval
- Fetches latest pNode list via `PNodeClient`
- Triggers geolocation lookups (async, batched)
- Saves snapshot to database

**GeolocationService** (`lib/services/geolocation_service.dart`)

- Extracts IP from node address
- Checks cache (DB + memory) before API call
- Queries ip-api.com (45 req/min limit)
- Processes queue in batches of 10 with 1s delay

**Database** (`lib/services/database.dart`)

- PostgreSQL connection via `postgres` package
- Auto-creates tables if missing
- Provides methods for CRUD operations
- Handles connection pooling

---

## Monitoring

### Health Check

```bash
curl https://prism-backend-dovs.onrender.com/health
```

### Database Queries

```sql
-- Check snapshot count
SELECT COUNT(*) FROM pnode_snapshots;

-- Recent snapshots
SELECT timestamp, COUNT(*) as nodes 
FROM pnode_snapshots 
GROUP BY timestamp 
ORDER BY timestamp DESC 
LIMIT 10;

-- Geolocation cache size
SELECT COUNT(*) FROM geolocation_cache;
```

### Logs (Render Dashboard)

- Polling service logs: `[PollingService] Fetched X nodes`
- Geolocation progress: `GeolocationService: X IPs queued`
- API requests: `[AI Backend] Request received`

---

## Testing

```bash
# Run tests
dart test

# Run with coverage
dart test --coverage=coverage

# Format code
dart format .

# Analyze
dart analyze
```

---

## Performance

**Storage:** ~60MB per month (231 nodes × 60s × 30 days)

**Geolocation:** Cached after first lookup, 10 IPs/second max

**API latency:** <200ms for most endpoints

**Database:** PostgreSQL handles 1000s of snapshots efficiently

---

## License

MIT License - Built for Xandeum Labs bounty program

---

## Links

- **Frontend:** [../orbit/README.md](../orbit/README.md)
- **Xandeum Docs:** [xandeum.network/docs](https://xandeum.network)
- **Dart Frog:** [dart-frog.dev](https://dart-frog.dev)

Built with ❤️ for decentralized storage on Solana## Features

- **Automated polling** - Fetches pNode list every 60s
- **Historical snapshots** - 30-day retention (~60MB storage)
- **Uptime scoring** - 7-day reliability percentage per node
- **Geolocation** - IP → country/city/ISP via ip-api.com
- **Network stats** - Total capacity, active nodes, version distribution
- **AI endpoint** - Proxies Claude/Gemini for frontend AI search
- **Health checks** - `/health` endpoint for uptime monitoring
- **CORS enabled** - Frontend can call from any origin

---
