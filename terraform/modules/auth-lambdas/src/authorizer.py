"""Custom OAuth2 JWT authorizer with two entry contracts sharing one validator.

1. API Gateway TOKEN authorizer contract (event has `authorizationToken`):
   returns an IAM Allow/Deny policy. This is the contract AWS API Gateway uses.
2. Plain HTTP contract (AWS_PROXY event, has `httpMethod`): returns 200/401/403.
   Used locally as the ingress-nginx `auth-url` backend, because LocalStack
   Community does not *enforce* API Gateway authorizers (Pro feature). Routing
   ingress auth through this same deployed Lambda means the exact code that
   protects the API in AWS is what is exercised end-to-end locally.

Configuration (environment variables):
  JWT_SECRET      HS256 signing secret (must match the token service)
  JWT_ISSUER      expected iss
  JWT_AUDIENCE    expected aud
  REQUIRED_SCOPE  scope required to invoke the API (default weather/read)
"""

import json
import os

import jwt_hs256


class AuthError(Exception):
    def __init__(self, status: int, message: str):
        super().__init__(message)
        self.status = status
        self.message = message


def validate(authorization_header: str) -> dict:
    """Validate `Authorization: Bearer <jwt>`; return claims or raise AuthError."""
    if not authorization_header or not authorization_header.startswith("Bearer "):
        raise AuthError(401, "missing bearer token")

    token = authorization_header[len("Bearer "):].strip()
    try:
        claims = jwt_hs256.verify(
            token,
            os.environ["JWT_SECRET"],
            os.environ["JWT_ISSUER"],
            os.environ["JWT_AUDIENCE"],
        )
    except jwt_hs256.JwtError as exc:
        raise AuthError(401, f"invalid token: {exc}")

    required_scope = os.getenv("REQUIRED_SCOPE", "weather/read")
    granted = (claims.get("scope") or "").split()
    if required_scope not in granted:
        raise AuthError(403, f"scope {required_scope!r} not granted")

    return claims


def _policy(effect: str, resource: str, principal: str, context: dict) -> dict:
    return {
        "principalId": principal,
        "policyDocument": {
            "Version": "2012-10-17",
            "Statement": [
                {"Action": "execute-api:Invoke", "Effect": effect, "Resource": resource}
            ],
        },
        "context": context,
    }


def _apigw_token_event(event: dict) -> dict:
    """API Gateway TOKEN authorizer contract."""
    try:
        claims = validate(event.get("authorizationToken", ""))
    except AuthError as exc:
        if exc.status == 401:
            # API Gateway maps this exact message to a 401 response.
            raise Exception("Unauthorized")
        return _policy("Deny", event["methodArn"], "anonymous", {"reason": exc.message})

    context = {"clientId": claims.get("client_id", ""), "scope": claims.get("scope", "")}
    return _policy("Allow", event["methodArn"], claims.get("sub", "client"), context)


def _http_event(event: dict) -> dict:
    """HTTP contract for ingress-nginx external auth (and direct smoke tests)."""
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    try:
        claims = validate(headers.get("authorization", ""))
    except AuthError as exc:
        body = {"error": "unauthorized" if exc.status == 401 else "forbidden", "detail": exc.message}
        response_headers = {"Content-Type": "application/json"}
        if exc.status == 401:
            response_headers["WWW-Authenticate"] = 'Bearer realm="max-weather"'
        return {"statusCode": exc.status, "headers": response_headers, "body": json.dumps(body)}

    return {
        "statusCode": 200,
        "headers": {
            "Content-Type": "application/json",
            # Propagated to the upstream app by ingress-nginx auth-response-headers.
            "X-Auth-Client-Id": claims.get("client_id", ""),
            "X-Auth-Scope": claims.get("scope", ""),
        },
        "body": json.dumps({"authorized": True}),
    }


def handler(event, context):
    if "authorizationToken" in event:
        return _apigw_token_event(event)
    return _http_event(event)
