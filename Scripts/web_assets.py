"""Keyless, model-directed Commons image search with bounded, verified downloads.

Only public-domain/CC0 images are offered for automatic insertion. Sources and
license metadata travel with the preview and the picture's alternative text.
"""
import hashlib
import io
import json
import re
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing, nullcontext
from itertools import islice
import time
from html import unescape
from pathlib import Path
from urllib.parse import urlencode, urlsplit
from urllib.request import Request, HTTPRedirectHandler, build_opener

try:
    import sqlite3
except ImportError:  # Some source-build interpreters omit this optional module.
    sqlite3 = None


USER_AGENT = "OfficeCursor/0.1 (https://github.com/genalyu/office-cursor)"
IMAGE_HOSTS = {"upload.wikimedia.org", "thumb.wikimedia.org"}
HOSTS = IMAGE_HOSTS | {"commons.wikimedia.org"}
CACHE_DB = Path.home() / "Library/Caches/io.github.genalyu.pptcursor/commons/thumbnails-v1.sqlite3"
CACHE_BYTES = 32 * 1024 * 1024
CACHE_AGE = 86400


def cached_pixels(key):
    if not key or sqlite3 is None:
        return None
    try:
        if not CACHE_DB.is_file():
            return None
        with closing(sqlite3.connect(CACHE_DB, timeout=0.05)) as db:
            row = db.execute("SELECT pixels, digest FROM thumbnails WHERE key=? AND created>=?",
                             (key, time.time() - CACHE_AGE)).fetchone()
        if row and isinstance(row[0], bytes) and hashlib.sha256(row[0]).digest() == row[1]:
            return row[0]
    except (OSError, sqlite3.Error):
        pass
    return None


def remember_pixels(key, pixels):
    if not key or sqlite3 is None or len(pixels) > CACHE_BYTES // 4:
        return
    try:
        CACHE_DB.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        with closing(sqlite3.connect(CACHE_DB, timeout=0.05)) as db, db:
            db.execute("""CREATE TABLE IF NOT EXISTS thumbnails
                          (key TEXT PRIMARY KEY, created REAL, pixels BLOB, digest BLOB)""")
            db.execute("DELETE FROM thumbnails WHERE created < ?", (time.time() - CACHE_AGE,))
            db.execute("INSERT OR REPLACE INTO thumbnails VALUES (?, ?, ?, ?)",
                       (key, time.time(), pixels, hashlib.sha256(pixels).digest()))
            # Both editors can publish at once. Enforce both bounds inside the write transaction.
            db.execute("""DELETE FROM thumbnails WHERE key IN (
                          SELECT key FROM (
                            SELECT key, row_number() OVER newest AS count,
                                   sum(length(pixels)) OVER newest AS bytes
                            FROM thumbnails WINDOW newest AS (ORDER BY created DESC, key)
                          ) WHERE count > 64 OR bytes > ?)""", (CACHE_BYTES,))
    except (OSError, sqlite3.Error):
        pass  # A read-only, busy or damaged cache must never block an edit.


def allowed_url(url):
    try:
        parts = urlsplit(url)
        return (parts.scheme == "https" and parts.hostname in HOSTS and parts.port is None
                and parts.username is None and parts.password is None and not parts.fragment)
    except (TypeError, ValueError):
        return False


class VerifiedRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        if not allowed_url(newurl):
            raise ValueError("素材地址重定向至不支持的来源")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def fetch(url, limit):
    if not allowed_url(url):
        raise ValueError("素材来源地址无效")
    request = Request(url, headers={"User-Agent": USER_AGENT, "Accept": "application/json,image/*"})
    with build_opener(VerifiedRedirect()).open(request, timeout=12) as response:
        payload = response.read(limit + 1)
    if len(payload) > limit:
        raise ValueError("素材文件超出大小限制")
    return payload


def plain(value):
    return unescape(re.sub(r"<[^>]*>", "", str(value)))[:500].strip()


def candidates(payload):
    pages = payload.get("query", {}).get("pages", [])
    if not isinstance(pages, list):
        return []
    result = []
    for page in sorted((p for p in pages if isinstance(p, dict)), key=lambda p: p.get("index", 999)):
        info = page.get("imageinfo")
        if not isinstance(info, list) or not info or not isinstance(info[0], dict):
            continue
        info = info[0]
        metadata = info.get("extmetadata")
        if not isinstance(metadata, dict):
            continue
        def value(key):
            entry = metadata.get(key, {})
            return plain(entry.get("value", "")) if isinstance(entry, dict) else ""
        license_name = value("LicenseShortName")
        if license_name.lower() not in {"public domain", "cc0", "cc0 1.0"}:
            continue
        image_url = info.get("thumburl") or info.get("url")
        page_url = info.get("descriptionurl")
        if not allowed_url(image_url) or not allowed_url(page_url):
            continue
        if urlsplit(image_url).hostname not in IMAGE_HOSTS or urlsplit(page_url).hostname != "commons.wikimedia.org":
            continue
        if not str(info.get("mime", "")).startswith("image/"):
            continue
        revision = info.get("sha1")
        key = (hashlib.sha256((image_url + "\n" + revision).encode()).hexdigest()
               if isinstance(revision, str) and re.fullmatch(r"[0-9a-zA-Z]{20,64}", revision) else None)
        result.append({"cacheKey": key, "title": plain(page.get("title", "Image")).removeprefix("File:"),
                       "sourceURL": page_url, "imageURL": image_url, "license": license_name,
                       "creator": value("Artist"), "credit": value("Credit")})
    return result


def search_images(query, directory, check_current=None, *, limit=3, prefer_titles=False):
    """Return at most three normalized local images and their trusted provenance."""
    from PIL import Image, ImageOps, UnidentifiedImageError
    if not isinstance(query, str) or not 1 <= len(query.strip()) <= 160:
        raise ValueError("素材搜索关键词无效")
    if any(ord(char) < 32 for char in query):
        raise ValueError("素材搜索关键词包含控制字符")
    if check_current:
        check_current()
    params = {"action": "query", "format": "json", "formatversion": 2,
              "generator": "search", "gsrsearch": query.strip(), "gsrnamespace": 6,
              "gsrlimit": 20, "prop": "imageinfo", "iiprop": "url|mime|extmetadata|sha1", "iiurlwidth": 1200,
              "iiextmetadatafilter": "LicenseShortName|Artist|Credit"}
    directory = Path(directory)
    directory.mkdir(parents=True, exist_ok=True)
    assets = []
    deadline = time.monotonic() + 35

    def candidate_batches():
        # Title matching helps distinguish a photo of a subject from a photo
        # merely taken by that subject (e.g. a telescope). Fall back to full text.
        phrase = " ".join(re.findall(r"\w+", query))
        title_terms = f'intitle:"{phrase}" filetype:bitmap' if prefer_titles and phrase else None
        searches = [title_terms, query.strip()] if title_terms else [query.strip()]
        # Commons' structured index can find eligible files outside the first
        # general result page. Its statements guide discovery only; candidates()
        # checks each file's current license and source independently.
        restricted = query.strip() + " filetype:bitmap haswbstatement:P6216=Q19652|P275=Q6938433"
        searches.append(restricted)
        seen = set()
        for terms in searches:
            if check_current:
                check_current()
            if len(assets) >= limit or time.monotonic() >= deadline or (terms == restricted and assets):
                return
            params["gsrsearch"] = terms
            payload = json.loads(fetch("https://commons.wikimedia.org/w/api.php?" + urlencode(params), 2_000_000))
            if not isinstance(payload, dict) or "error" in payload:
                raise ValueError("素材搜索返回格式无效")
            items = candidates(payload)
            if terms == title_terms:
                items.sort(key=lambda item: not Path(item["title"]).stem.casefold().startswith(phrase.casefold()))
            fresh = []
            for item in items:
                if item["sourceURL"] not in seen:
                    seen.add(item["sourceURL"])
                    fresh.append(item)
            remaining = iter(fresh)
            while len(assets) < limit and time.monotonic() < deadline:
                batch = list(islice(remaining, min(2, limit - len(assets))))
                if not batch:
                    break
                yield batch

    def download(item):
        pixels = cached_pixels(item["cacheKey"])
        if pixels is not None:
            return pixels, True
        try:
            return fetch(item["imageURL"], 8_000_000), False
        except (OSError, ValueError):
            return None, False

    # Commons metadata stays serial. Overlap at most two thumbnail reads while
    # decoding one image at a time, retaining search rank even on slow responses.
    workers = ThreadPoolExecutor(max_workers=2) if limit > 1 else nullcontext()
    with workers as pool:
        for batch in candidate_batches():
            if check_current:
                check_current()
            downloads = pool.map(download, batch) if pool and len(batch) > 1 else map(download, batch)
            for item, (data, cached) in zip(batch, downloads):
                if check_current:
                    check_current()
                if data is None:
                    continue
                key = item.pop("cacheKey")
                path = directory / f"web-{len(assets)}.png"
                try:
                    if cached:
                        path.write_bytes(data)
                    else:
                        with Image.open(io.BytesIO(data)) as original:
                            if original.format not in {"PNG", "JPEG", "WEBP"} or original.width * original.height > 30_000_000:
                                continue
                            image = ImageOps.exif_transpose(original)
                            image.thumbnail((1600, 1600), Image.Resampling.LANCZOS)
                            image.convert("RGBA").save(path)
                        if key:
                            remember_pixels(key, path.read_bytes())
                    assets.append({**item, "path": path})
                except (OSError, ValueError, UnidentifiedImageError, Image.DecompressionBombError):
                    continue
    if check_current:
        check_current()
    return assets
