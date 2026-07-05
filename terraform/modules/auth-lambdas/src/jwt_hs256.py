"""Minimal HS256 JWT encode/verify using only the Python stdlib.

Used by the local OAuth2 simulation (token service + custom authorizer) so the
Lambda packages need no third-party dependencies. In the real AWS environments
API Gateway validates Cognito-issued RS256 tokens natively (COGNITO_USER_POOLS
authorizer), so this module is only on the code path for local / demo tokens.
"""

import base64
import hashlib
import hmac
import json
import time


def _b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def _b64url_decode(segment: str) -> bytes:
    return base64.urlsafe_b64decode(segment + "=" * (-len(segment) % 4))


def encode(claims: dict, secret: str) -> str:
    header = _b64url_encode(json.dumps({"alg": "HS256", "typ": "JWT"}).encode())
    payload = _b64url_encode(json.dumps(claims, separators=(",", ":")).encode())
    signing_input = f"{header}.{payload}".encode()
    signature = _b64url_encode(hmac.new(secret.encode(), signing_input, hashlib.sha256).digest())
    return f"{header}.{payload}.{signature}"


class JwtError(Exception):
    pass


def verify(token: str, secret: str, issuer: str, audience: str) -> dict:
    """Return the claims dict; raise JwtError on any validation failure."""
    try:
        header_seg, payload_seg, signature_seg = token.split(".")
    except ValueError:
        raise JwtError("malformed token")

    signing_input = f"{header_seg}.{payload_seg}".encode()
    expected = hmac.new(secret.encode(), signing_input, hashlib.sha256).digest()
    if not hmac.compare_digest(expected, _b64url_decode(signature_seg)):
        raise JwtError("bad signature")

    header = json.loads(_b64url_decode(header_seg))
    if header.get("alg") != "HS256":
        raise JwtError("unexpected alg")

    claims = json.loads(_b64url_decode(payload_seg))
    now = int(time.time())
    if claims.get("exp", 0) < now:
        raise JwtError("token expired")
    if claims.get("iss") != issuer:
        raise JwtError("bad issuer")
    if claims.get("aud") != audience:
        raise JwtError("bad audience")
    return claims
