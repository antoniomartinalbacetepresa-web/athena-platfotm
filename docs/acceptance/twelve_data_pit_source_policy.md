# Twelve Data preview provenance at the PIT boundary

Acceptance dependency: CORE-001. This increment closes a synthetic regression,
not licensed real-data acceptance or measured 365-day coverage.

The daily preview adapter still returns `historicalPointInTimeEligible=false`.
Its provider identity must also be rejected independently of that flag, including
when a caller relabels the batch or imports records directly into SQLite.

The common source validator now applies the existing Twelve Data storage refusal
after URL/HTML decoding and punctuation/case normalization. Repository writes,
repository reads, backfill preflight and PIT outcome/benchmark price selection
share this validator. Per-row `sourceProvider` metadata is checked as well as
the batch provider. A rejected row rolls back the batch. Imported preview rows
are excluded on read without deleting historical records, and cannot displace
an eligible synthetic control price at the same observation time.

Regression: `backend/tests/test_twelve_data_pit_source_policy.py`. All prices,
instruments and databases in this regression are explicitly synthetic. Before
the fix, 12 of its 15 cases failed; the other three covered existing behavior.
With the fix, all 15 pass. The combined focused suite has 124 passing tests:

```sh
cd backend
python -m pytest -q tests/test_twelve_data_pit_source_policy.py \
  tests/test_twelve_data_history_service.py \
  tests/test_market_pit_price_source_provenance.py \
  tests/test_market_history.py tests/test_market_observation_backfill_service.py
```

Cloud execution baseline: Python 3.12.14 and the repository's backend
requirements in an isolated virtual environment; starting branch SHA
`9419d95a4710cd952a1b32a5e16a9342d3a3aa37`. Synthetic tests run with inherited
HTTP/SOCKS proxy variables unset to avoid requiring optional SOCKS transport at
application import. This is a test-process setting, not an application change.
Exact final SHA and local/global CI results belong in the execution report.

Remaining: documented provider usage/storage rights, historical availability
policy, real coverage and independent corporate-action reconciliation. No real
provider requests or broker connections are needed for this regression. Next
step: implement and test the licensed provenance-to-persistence bridge only
after its rights and availability contract is established; continue synthetic
integration while that evidence is pending.


## Public terms rechecked — 28 November 2026

Opened official [terms](https://twelvedata.com/terms) and
[usage guide](https://support.twelvedata.com/en/articles/5332349-commercial-and-personal-usage).
Sections2.2/2.3/16 condition internal storage, non-display use, caching duration,
redistribution and retention on the actual subscription and third-party rules.
The usage guide distinguishes individual/internal use from business/external
use and flags hosted MCP and AI training as separate licensing considerations.
Its business-display statements are not sufficiently consistent to infer this
application's permissions from a plan name alone. Public pages do not identify
this owner's subscription, instrument entitlements or retention window.

Required before enabling real persistence: provider confirmation covering the
specific account, instruments/exchanges, internal versus external audience,
OHLCV retention/cache duration and deletion, analytics/non-display/AI use, plus
capture availability and corporate-action policy. No purchase, provider API
request, real-data import or change to the existing refusal was performed.
The adapter and synthetic flow remain testable independently of this gate.


## Reactive per-instance request protection — 28 November 2026

The existing adapter now raises TwelveDataRateLimitError (still a
TwelveDataHistoryError) after HTTP429 or a JSON429 response. Retry-After seconds
and aware HTTP dates establish a monotonic cooldown; no automatic retries or
sleeps occur. A lock serializes the check/request transition. Invalid identity,
key and range still fail before HTTP. Success preserves PIT-ineligible rows.

The default local wait is 60 seconds (configurable 1..3600). The exception exposes
a remaining-wait hint capped at 3600, while a valid 7200-second provider delay
continues blocking HTTP after the first hour. Giant numeric headers are parsed
without unbounded integer conversion; the internal arithmetic bound is 2^31-1
seconds. This is a defensive local policy, not the provider's quota contract.
State is per adapter instance and not persisted or shared across processes or
new instances. It does not prove daily/minute credit allocation or readiness.

Official sources opened 28 November:
[Credits](https://support.twelvedata.com/en/articles/5615854-credits) and
[API introduction](https://twelvedata.com/docs/introduction/libraries).
They describe plan-dependent credit limits,429 and header authentication; they
do not establish this account's entitlements, storage rights or reset state.
No authenticated provider query, credential, real price cache or import was used.
Synthetic MockTransport regressions cover expiry, concurrent calls, clock
rollback, long delays and sanitization. Real storage/PIT/365-day gates remain.
