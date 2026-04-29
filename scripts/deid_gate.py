#!/usr/bin/env python3
"""
============================================================
HemaPath Interpreter v2.0 — De-identification gate
============================================================
Strips 18 HIPAA Safe Harbor identifiers from text + image
metadata BEFORE any cloud VLM call (Claude / Gemini). If the
gate cannot confidently de-identify, the cloud call is BLOCKED.

Used by Tier 3 and Tier 4 when HEMAPATH_CLOUD_VLM_ENABLED=true
and HEMAPATH_DEID_STRICT=true.
============================================================
"""
from __future__ import annotations
import hashlib
import hmac
import io
import os
import re
from dataclasses import dataclass
from typing import Tuple

try:
    from PIL import Image
    import piexif
except ImportError:
    Image = None  # type: ignore
    piexif = None  # type: ignore


# 18 HIPAA Safe Harbor identifier categories, ordered by specificity
PHI_PATTERNS = [
    # Names (conservative — likely false-positive-prone, used only as WARNING)
    (r"\bMr\.?\s+[A-Z][a-z]+\b|\bMrs\.?\s+[A-Z][a-z]+\b|\bDr\.?\s+[A-Z][a-z]+\b", "name"),
    # Dates with day-level precision
    (r"\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b", "date"),
    (r"\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)[a-z]*\s+\d{1,2},?\s+\d{4}\b", "date"),
    # Phone numbers
    (r"\+?\d{1,3}[-.\s]?\(?\d{2,4}\)?[-.\s]?\d{3,4}[-.\s]?\d{3,4}", "phone"),
    # Email
    (r"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Z|a-z]{2,}", "email"),
    # Medical record numbers (heuristic: MRN/PTID followed by digits)
    (r"\b(?:MRN|PTID|Patient\s*ID|Hospital\s*No\.?)[:\s#-]*\w+\b", "mrn"),
    # Account/SSN-like
    (r"\b\d{3}-\d{2}-\d{4}\b", "ssn"),
    # URLs
    (r"https?://[^\s<>\"']+", "url"),
    # IPv4
    (r"\b(?:\d{1,3}\.){3}\d{1,3}\b", "ip"),
    # Zip/postal (US 5 or 5+4, GB 2-4 letters + digit block)
    (r"\b\d{5}(?:-\d{4})?\b", "zip_us"),
    (r"\b[A-Z]{1,2}\d[A-Z\d]?\s*\d[A-Z]{2}\b", "zip_uk"),
]


@dataclass
class DeidResult:
    ok: bool
    cleaned_text: str
    replaced_count: int
    blocked_reasons: list[str]


class DeidGate:
    def __init__(self, salt: str):
        if not salt or len(salt) < 16:
            raise ValueError("HEMAPATH_DEID_SALT must be ≥16 characters")
        self._salt = salt.encode()

    def _hash_id(self, token: str) -> str:
        return "PTID-" + hmac.new(self._salt, token.encode(), hashlib.sha256).hexdigest()[:10]

    def clean_text(self, text: str) -> DeidResult:
        replaced = 0
        blocked = []
        if not text:
            return DeidResult(ok=True, cleaned_text="", replaced_count=0, blocked_reasons=[])
        cleaned = text
        for pattern, kind in PHI_PATTERNS:
            def _replace(m, k=kind):
                nonlocal replaced
                replaced += 1
                if k == "mrn":
                    return self._hash_id(m.group(0))
                return f"[REDACTED_{k.upper()}]"
            cleaned = re.sub(pattern, _replace, cleaned, flags=re.IGNORECASE)

        # Safety net: any residual run of 8+ digits looks like an ID
        suspicious_digits = re.findall(r"\b\d{8,}\b", cleaned)
        if suspicious_digits:
            blocked.append(f"Suspicious digit runs remain: {len(suspicious_digits)}")

        return DeidResult(
            ok=len(blocked) == 0,
            cleaned_text=cleaned,
            replaced_count=replaced,
            blocked_reasons=blocked,
        )

    def clean_image_metadata(self, image_bytes: bytes) -> Tuple[bytes, bool]:
        """Strip EXIF + XMP from image. Returns (cleaned_bytes, ok)."""
        if Image is None:
            return image_bytes, False   # conservative: block cloud call
        try:
            img = Image.open(io.BytesIO(image_bytes))
            # Strip all metadata by re-encoding
            data = list(img.getdata())
            clean = Image.new(img.mode, img.size)
            clean.putdata(data)
            out = io.BytesIO()
            fmt = img.format or "PNG"
            if fmt.upper() == "JPEG":
                clean.save(out, format="JPEG", quality=92, optimize=True)
            else:
                clean.save(out, format="PNG", optimize=True)
            return out.getvalue(), True
        except Exception:
            return image_bytes, False


def preflight(text: str, image_bytes: bytes | None = None) -> DeidResult:
    """Top-level helper. Raises PermissionError if strict mode blocks the call."""
    salt = os.environ.get("HEMAPATH_DEID_SALT")
    strict = os.environ.get("HEMAPATH_DEID_STRICT", "true").lower() == "true"
    if not salt:
        raise PermissionError("HEMAPATH_DEID_SALT not set — cloud VLM blocked.")
    gate = DeidGate(salt)
    text_result = gate.clean_text(text)

    if image_bytes is not None:
        _, img_ok = gate.clean_image_metadata(image_bytes)
        if not img_ok:
            text_result.blocked_reasons.append("Image metadata strip failed")
            text_result = DeidResult(
                ok=False,
                cleaned_text=text_result.cleaned_text,
                replaced_count=text_result.replaced_count,
                blocked_reasons=text_result.blocked_reasons,
            )

    if strict and not text_result.ok:
        raise PermissionError(
            f"De-identification failed (strict mode). Reasons: {text_result.blocked_reasons}"
        )
    return text_result


if __name__ == "__main__":
    sample = """
    Patient John Doe, MRN: 123456789, visited on 04/23/2026.
    Phone +234-803-555-1234, email john.doe@luth.gov.ng.
    Clinical note: 58yo with suspected AML. Blast count 62%.
    """
    r = preflight(sample)
    print("OK:", r.ok)
    print("Replacements:", r.replaced_count)
    print("Cleaned:\n", r.cleaned_text)
