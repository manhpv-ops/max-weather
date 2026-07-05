"""OAuth2 token endpoint (client_credentials grant) for the local simulation.

Deployed behind API Gateway as POST /oauth/token. Mirrors the Cognito
`/oauth2/token` contract closely enough that the same Postman collection works
against both this endpoint (local) and Cognito (stg/prod) by swapping the
environment's token_url.

Configuration (environment variables):
  JWT_SECRET          HS256 signing secret
  JWT_ISSUER          iss claim
  JWT_AUDIENCE        aud claim
  TOKEN_TTL_SECONDS   token lifetime (default 3600)
  OAUTH_CLIENTS       JSON: {"client_id": {"client_secret": "...", "scopes": ["weather/read"]}}
"""

import base64
import json
import os
import time
import uuid
from urllib.parse import parse_qs

import jwt_hs256


def _response(status: int, body: dict) -> dict:
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json", "Cache-Control": "no-store"},
        "body": json.dumps(body),
    }


def _extract_credentials(event: dict) -> tuple[str | None, str | None, str | None]:
    """Support both HTTP Basic auth and form-encoded client_id/client_secret."""
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    body = event.get("body") or ""
    if event.get("isBase64Encoded"):
        body = base64.b64decode(body).decode()

    form = {k: v[0] for k, v in parse_qs(body).items()}
    if not form and body.strip().startswith("{"):
        form = json.loads(body)

    client_id, client_secret = form.get("client_id"), form.get("client_secret")

    auth_header = headers.get("authorization", "")
    if auth_header.startswith("Basic "):
        decoded = base64.b64decode(auth_header[6:]).decode()
        client_id, _, client_secret = decoded.partition(":")

    return client_id, client_secret, form.get("grant_type")


def handler(event, context):
    client_id, client_secret, grant_type = _extract_credentials(event)

    if grant_type != "client_credentials":
        return _response(400, {"error": "unsupported_grant_type"})

    clients = json.loads(os.environ["OAUTH_CLIENTS"])
    client = clients.get(client_id or "")
    if client is None or client.get("client_secret") != client_secret:
        return _response(401, {"error": "invalid_client"})

    ttl = int(os.getenv("TOKEN_TTL_SECONDS", "3600"))
    now = int(time.time())
    claims = {
        "iss": os.environ["JWT_ISSUER"],
        "aud": os.environ["JWT_AUDIENCE"],
        "sub": client_id,
        "client_id": client_id,
        "scope": " ".join(client.get("scopes", [])),
        "token_use": "access",
        "jti": str(uuid.uuid4()),
        "iat": now,
        "exp": now + ttl,
    }
    token = jwt_hs256.encode(claims, os.environ["JWT_SECRET"])
    return _response(200, {"access_token": token, "token_type": "Bearer", "expires_in": ttl})
