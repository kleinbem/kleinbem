#!/usr/bin/env python3
"""Sync the Latest Writing section in README.md from https://www.kleinbem.dev/rss.xml."""

from __future__ import annotations

import email.utils
import html
import http.client
import re
import sys
import urllib.parse
import xml.etree.ElementTree as ET
from pathlib import Path

FEED_URL = "https://www.kleinbem.dev/rss.xml"
ALLOWED_HOST = "www.kleinbem.dev"
START_MARKER = "<!-- BLOG-POST-LIST:START -->"
END_MARKER = "<!-- BLOG-POST-LIST:END -->"
MAX_POSTS = 5
MAX_FEED_BYTES = 1_048_576


def _fetch_rss(url: str, *, timeout_s: float = 15.0) -> str:
    current = url
    for _ in range(4):
        parts = urllib.parse.urlsplit(current)
        if parts.scheme != "https" or parts.netloc.lower() != ALLOWED_HOST:
            raise ValueError(
                f"Only HTTPS URLs on {ALLOWED_HOST} are allowed: {current!r}"
            )
        path = parts.path or "/"
        if parts.query:
            path = f"{path}?{parts.query}"
        conn = http.client.HTTPSConnection(parts.netloc, timeout=timeout_s)
        try:
            conn.request(
                "GET",
                path,
                headers={"User-Agent": "kleinbem-readme-sync/1.0"},
            )
            resp = conn.getresponse()
            status = resp.status
            location = resp.getheader("Location")
            body = resp.read(MAX_FEED_BYTES + 1)
        finally:
            conn.close()
        if len(body) > MAX_FEED_BYTES:
            raise OSError(f"RSS feed exceeded {MAX_FEED_BYTES} bytes: {current}")
        if status in (301, 302, 303, 307, 308) and location:
            current = urllib.parse.urljoin(current, location)
            continue
        if not (200 <= status < 300):
            raise OSError(f"HTTP {status} fetching {current}")
        return body.decode("utf-8", errors="replace")
    raise OSError(f"Too many redirects fetching {url}")


def _escape_md_title(title: str) -> str:
    """Escape HTML and Markdown metacharacters so feed titles render literally."""
    cleaned = html.escape(" ".join(title.split()), quote=False)
    return re.sub(r"([\\\[\]`*_~])", r"\\\1", cleaned)


def _sanitize_blog_url(link: str) -> str | None:
    """Validate and percent-encode a canonical blog URL on ALLOWED_HOST."""
    if not link or any(
        ch.isspace() or ord(ch) < 0x20 or ord(ch) == 0x7F for ch in link
    ):
        return None
    parsed = urllib.parse.urlsplit(link)
    if (
        parsed.scheme != "https"
        or parsed.netloc.lower() != ALLOWED_HOST
        or parsed.username
        or parsed.password
        or not parsed.path.startswith("/blog/")
    ):
        return None
    raw_segments = [seg for seg in parsed.path.split("/") if seg]
    if len(raw_segments) < 2 or raw_segments[0] != "blog":
        return None
    encoded_segments: list[str] = []
    for seg in raw_segments:
        decoded = urllib.parse.unquote(seg)
        if decoded in {".", ".."} or "/" in decoded or "\\" in decoded:
            return None
        encoded_segments.append(urllib.parse.quote(decoded, safe="-._~"))
    return f"https://{ALLOWED_HOST}/{'/'.join(encoded_segments)}"


def _format_pub_date(raw: str) -> str:
    if not raw.strip():
        return ""
    try:
        dt = email.utils.parsedate_to_datetime(raw.strip())
    except (TypeError, ValueError):
        return ""
    return f" ({dt.strftime('%Y-%m-%d')})"


def parse_feed(xml_text: str, *, limit: int = MAX_POSTS) -> list[str]:
    """Extract up to `limit` Markdown bullets from an RSS 2.0 feed."""
    root = ET.fromstring(xml_text)  # noqa: S314 — trusted HTTPS feed on ALLOWED_HOST with 1 MiB cap
    bullets: list[str] = []
    for item in root.findall("./channel/item"):
        title = (item.findtext("title") or "").strip()
        link = (item.findtext("link") or "").strip()
        pub_date = (item.findtext("pubDate") or "").strip()
        safe_url = _sanitize_blog_url(link)
        if not title or safe_url is None:
            continue
        bullets.append(
            f"- [{_escape_md_title(title)}]({safe_url}){_format_pub_date(pub_date)}"
        )
        if len(bullets) >= limit:
            break
    return bullets


def update_readme(readme_path: Path, bullets: list[str]) -> bool:
    """Replace text between START_MARKER and END_MARKER. Returns True if modified."""
    if not bullets:
        raise ValueError(
            "RSS feed returned zero valid blog posts; refusing to clear README"
        )
    original = readme_path.read_text(encoding="utf-8")
    pattern = re.compile(
        rf"({re.escape(START_MARKER)}\r?\n)(.*?)(?:\r?\n)?({re.escape(END_MARKER)})",
        flags=re.DOTALL,
    )
    if not pattern.search(original):
        raise ValueError(
            f"Markers {START_MARKER} / {END_MARKER} not found in {readme_path}"
        )
    replacement = "\n".join(bullets)
    updated = pattern.sub(
        lambda m: f"{m.group(1)}{replacement}\n{m.group(3)}", original, count=1
    )
    if updated == original:
        return False
    readme_path.write_text(updated, encoding="utf-8")
    return True


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    xml_text = _fetch_rss(FEED_URL)
    bullets = parse_feed(xml_text)
    changed = update_readme(repo_root / "README.md", bullets)
    print(f"Synced {len(bullets)} post(s) ({'updated' if changed else 'unchanged'}).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
