# Prism Backend - Quick Start

## What is this?

Production-ready Dart backend server that:

- Polls Xandeum pNode network every 60 seconds
- Stores historical data in PostgreSQL
- Provides REST API for Flutter app

## Tech Stack

- **Framework**: Dart Frog (minimalistic, like Express for Dart)
- **Database**: PostgreSQL
- **Hosting**: Fly.io (free tier)

## Local Testing

1. **Start without database** (API will fail but server runs):

```bash
cd prism_backend
dart_frog dev
```

1. **With PostgreSQL**:

```bash
# Install PostgreSQL
brew install postgresql@15
brew services start postgresql@15

# Create database
createdb prism

# Set credentials
cp .env.example .env
# Edit .env with your password

# Run server
dart_frog dev
```

Server: `http://localhost:8080`

## API Endpoints

```
GET /                    → API docs
GET /health              → Health check
GET /api/nodes           → Latest 150 nodes
GET /api/nodes/:pubkey   → Node details + 7-day history
GET /api/stats           → Network totals
GET /api/stats/versions  → Version distribution
```

## Deploy to Production

```bash
# Install Fly CLI
curl -L https://fly.io/install.sh | sh

# Login
fly auth login

# Create app + database
fly launch
fly postgres create --name prism-backend-db
fly postgres attach prism-backend-db

# Deploy
fly deploy
```

Your API will be at: `https://prism-backend.fly.dev`

## Flutter Integration

```dart
// Get all nodes
final response = await http.get(
  Uri.parse('https://prism-backend.fly.dev/api/nodes'),
);
final nodes = jsonDecode(response.body)['nodes'];

// Get node details
final details = await http.get(
  Uri.parse('https://prism-backend.fly.dev/api/nodes/$pubkey'),
);
```

## Architecture

```
pNode Network (9 endpoints)
         ↓
    Polling Service (60s interval)
         ↓
    PostgreSQL Database
         ↓
    REST API (Dart Frog)
         ↓
    Flutter App (Orbit)
```

## Calculated Metrics

1. **Uptime Score**: `(snapshots_count / expected_snapshots) * 100`
   - Based on 7-day history
   - Tells you node reliability

2. **Storage Efficiency**: `(storage_used / storage_committed) * 100`
   - Shows how much allocated space is actually used
   - Helps identify wasted capacity

3. **Version Distribution**: Counts nodes per software version
   - Useful for compatibility tracking

## Cost

**FREE** on Fly.io:

- 3 VMs with 256MB RAM
- 1GB PostgreSQL
- 160GB bandwidth/month

Should handle ~1000 req/min easily.

## Troubleshooting

**Server won't start:**

- Check PostgreSQL is running: `pg_isready`
- Check `.env` file exists with correct credentials

**No data in API:**

- Wait 60 seconds for first poll
- Check logs: `fly logs` (production) or terminal output (local)

**Database connection failed:**

- Verify `DB_HOST`, `DB_USER`, `DB_PASSWORD` in `.env`
- Try: `psql -U postgres -d prism -c "SELECT 1"`

## Next Steps

1. ✅ Backend deployed
2. 🔲 Build Flutter app
3. 🔲 Connect Flutter to API
4. 🔲 Add charts/animations
5. 🔲 Deploy Flutter web to Vercel
6. 🔲 Build APK for Solana dApp Store
