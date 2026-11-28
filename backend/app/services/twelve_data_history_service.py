"""Read-only Twelve Data daily equity history, without PIT or licensing claims."""

from __future__ import annotations

from collections.abc import Callable
from datetime import date, datetime, timezone
from email.utils import parsedate_to_datetime
from math import ceil
from threading import Lock
from time import monotonic
from decimal import Decimal, InvalidOperation
from math import isfinite
import re
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

import httpx


_ASCII_DECIMAL = re.compile(
    r"[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?"
)


class TwelveDataHistoryError(ValueError):
    """A provider result could not be safely normalized."""


class TwelveDataRateLimitError(TwelveDataHistoryError):
    """A reactive per-instance cooldown; not a provider quota allocation."""

    def __init__(self, retry_after_seconds: int) -> None:
        super().__init__("Twelve Data rate limit reached")
        self.retry_after_seconds = retry_after_seconds


class TwelveDataHistoryService:
    URL = "https://api.twelvedata.com/time_series"
    MAX_BARS = 5000
    # Defensive local arithmetic bound (~68 years), not a provider quota or retry.
    MAX_INTERNAL_COOLDOWN_SECONDS = 2**31 - 1

    def __init__(
        self,
        client: httpx.Client,
        *,
        api_key: str,
        clock: Callable[[], datetime] = lambda: datetime.now(timezone.utc),
        monotonic_clock: Callable[[], float] = monotonic,
        default_retry_after_seconds: int = 60,
    ) -> None:
        self._client = client
        self._api_key = api_key.strip()
        self._clock = clock
        if type(default_retry_after_seconds) is not int or not 1 <= default_retry_after_seconds <= 3600:
            raise ValueError("invalid Twelve Data cooldown policy")
        self._default_retry_after_seconds = default_retry_after_seconds
        self._monotonic_clock = monotonic_clock
        self._cooldown_deadline: float | None = None
        self._request_lock = Lock()

    def _monotonic_now(self) -> float:
        value = self._monotonic_clock()
        if type(value) not in (int, float) or not isfinite(value):
            raise TwelveDataHistoryError("invalid history monotonic clock")
        return value

    def _retry_after(self, header: str | None) -> int:
        if header is None:
            return self._default_retry_after_seconds
        text = header.strip()
        if re.fullmatch(r"[0-9]+", text):
            digits = text.lstrip("0") or "0"
            maximum = self.MAX_INTERNAL_COOLDOWN_SECONDS
            return maximum if len(digits) > 10 else max(1, min(maximum, int(digits)))
        try:
            retry_at = parsedate_to_datetime(text)
            if retry_at.utcoffset() is None:
                return self._default_retry_after_seconds
        except (TypeError, ValueError, OverflowError):
            return self._default_retry_after_seconds
        now = self._clock()
        if not isinstance(now, datetime) or now.utcoffset() is None:
            raise TwelveDataHistoryError("history clock must be timezone-aware")
        return max(1, min(self.MAX_INTERNAL_COOLDOWN_SECONDS,
                          ceil((retry_at - now).total_seconds())))

    def _rate_limited(self, response: httpx.Response) -> None:
        delay = self._retry_after(response.headers.get("Retry-After"))
        self._cooldown_deadline = self._monotonic_now() + delay
        raise TwelveDataRateLimitError(min(3600, delay))

    def get_history(
        self,
        *,
        symbol: str,
        mic: str,
        currency: str,
        exchange_timezone: str,
        start: date,
        end: date,
        limit: int,
    ) -> list[dict[str, object]]:
        """Return ordered rows that are ineligible for PIT research or storage by default."""
        if (
            not re.fullmatch(r"[A-Z0-9][A-Z0-9.-]{0,23}", symbol)
            or not re.fullmatch(r"[A-Z0-9]{4}", mic)
            or not re.fullmatch(r"[A-Z]{3}", currency)
        ):
            raise TwelveDataHistoryError("invalid Twelve Data instrument identity")
        try:
            venue_timezone = ZoneInfo(exchange_timezone)
        except (ZoneInfoNotFoundError, ValueError):
            raise TwelveDataHistoryError("invalid exchange timezone") from None
        if type(start) is not date or type(end) is not date or start > end:
            raise TwelveDataHistoryError("invalid daily history range")
        if type(limit) is not int or not 1 <= limit <= self.MAX_BARS:
            raise TwelveDataHistoryError("invalid daily history limit")
        if not self._api_key or not self._api_key.isascii() or not self._api_key.isprintable():
            raise TwelveDataHistoryError("Twelve Data key is missing or invalid")

        # Serialize the reactive check/request transition, so another thread cannot
        # pass the check while a 429 response is establishing this instance's block.
        with self._request_lock:
            now = self._monotonic_now()
            remaining = self._cooldown_deadline - now if self._cooldown_deadline is not None else 0
            if remaining > 0:
                raise TwelveDataRateLimitError(max(1, min(3600, ceil(remaining))))
            try:
                response = self._client.get(
                    self.URL,
                    params={
                        "symbol": symbol, "mic_code": mic, "interval": "1day",
                        "start_date": start.isoformat(), "end_date": end.isoformat(),
                        "outputsize": limit, "adjust": "none",
                    },
                    headers={"Authorization": f"apikey {self._api_key}"},
                    follow_redirects=False,
                    timeout=15.0,
                )
            except (httpx.RequestError, httpx.InvalidURL):
                raise TwelveDataHistoryError("Twelve Data history request failed") from None
            if response.status_code == 429:
                self._rate_limited(response)
            if response.status_code != 200:
                raise TwelveDataHistoryError("Twelve Data history request rejected")

            try:
                payload = response.json()
            except ValueError:
                raise TwelveDataHistoryError("invalid Twelve Data JSON") from None
            if not isinstance(payload, dict):
                raise TwelveDataHistoryError("invalid Twelve Data history response")
            if payload.get("code") in (429, "429"):
                self._rate_limited(response)
        if payload.get("status") != "ok":
            raise TwelveDataHistoryError("Twelve Data history request rejected")
        meta = payload.get("meta")
        expected = {
            "symbol": symbol, "mic_code": mic, "currency": currency,
            "exchange_timezone": exchange_timezone, "interval": "1day",
        }
        if not isinstance(meta, dict) or any(meta.get(key) != value for key, value in expected.items()):
            raise TwelveDataHistoryError("Twelve Data history identity mismatch")
        values = payload.get("values")
        if not isinstance(values, list) or len(values) > limit:
            raise TwelveDataHistoryError("invalid Twelve Data history row count")

        retrieved_at = self._clock()
        if not isinstance(retrieved_at, datetime) or retrieved_at.utcoffset() is None:
            raise TwelveDataHistoryError("history clock must be timezone-aware")
        venue_today = retrieved_at.astimezone(venue_timezone).date()
        retrieved_iso = retrieved_at.astimezone(timezone.utc).isoformat()
        bars = {}
        for row in values:
            session, bar = self._parse_row(row)
            if not start <= session <= end or session >= venue_today or session in bars:
                raise TwelveDataHistoryError("out-of-range, current or duplicate daily session")
            bars[session] = {
                **bar, "symbol": symbol, "mic": mic, "currency": currency,
                "exchangeTimezone": exchange_timezone, "sessionDate": session.isoformat(),
                "retrievedAt": retrieved_iso, "sourceProvider": "twelve_data",
                "historicalPointInTimeEligible": False,
            }
        return [bars[session] for session in sorted(bars)]

    @staticmethod
    def _numeric_text(value: object) -> str:
        # Provider JSON may contain a number or a decimal string. Validate its
        # spelling before conversion: float()/Decimal() also accept Python-only
        # underscores, Unicode digits and surrounding whitespace.
        if type(value) not in (str, int, float):
            raise TwelveDataHistoryError("invalid Twelve Data numeric representation")
        text = value if type(value) is str else str(value)
        if _ASCII_DECIMAL.fullmatch(text) is None:
            raise TwelveDataHistoryError("invalid Twelve Data numeric representation")
        return text

    @staticmethod
    def _parse_row(row: object) -> tuple[date, dict[str, float | int]]:
        if not isinstance(row, dict):
            raise TwelveDataHistoryError("invalid Twelve Data history row")
        try:
            session = date.fromisoformat(row["datetime"])
            if session.isoformat() != row["datetime"]:
                raise ValueError
            prices = {
                field: float(TwelveDataHistoryService._numeric_text(row[field]))
                for field in ("open", "high", "low", "close")
            }
            volume = Decimal(TwelveDataHistoryService._numeric_text(row["volume"]))
        except (KeyError, TypeError, ValueError, OverflowError, InvalidOperation):
            raise TwelveDataHistoryError("invalid Twelve Data OHLCV row") from None
        if any(
            isinstance(row[field], bool) or not isfinite(price) or price <= 0
            for field, price in prices.items()
        ):
            raise TwelveDataHistoryError("invalid Twelve Data price")
        if (
            prices["low"] > min(prices["open"], prices["close"])
            or prices["high"] < max(prices["open"], prices["close"])
        ):
            raise TwelveDataHistoryError("inconsistent Twelve Data OHLC range")
        if not volume.is_finite() or not 0 <= volume <= 2**63 - 1 or volume != volume.to_integral_value():
            raise TwelveDataHistoryError("invalid Twelve Data volume")
        return session, {**prices, "volume": int(volume)}
