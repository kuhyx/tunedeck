"""POST /api/call: auth, validation, dispatch to the core."""

from __future__ import annotations

import json

from conftest import TOKEN, Live
from http_util import request

AUTH = {"X-Tunedeck-Token": TOKEN, "Content-Type": "application/json"}


def _post(live: Live, payload: object, headers: dict[str, str] = AUTH) -> int:
    return request(
        live.port,
        "POST",
        "/api/call",
        headers=headers,
        body=json.dumps(payload).encode(),
    ).status


def test_call_dispatches_to_core(live: Live) -> None:
    reply = request(
        live.port,
        "POST",
        "/api/call",
        headers=AUTH,
        body=json.dumps({"method": "capabilities", "params": {"a": 1}}).encode(),
    )
    assert reply.status == 200
    assert reply.headers["content-type"] == "application/json"
    assert reply.json() == {"ok": True, "method": "capabilities", "params": {"a": 1}}
    assert live.core.calls == [("capabilities", {"a": 1})]


def test_params_default_to_empty(live: Live) -> None:
    assert _post(live, {"method": "rss.list"}) == 200
    assert live.core.calls == [("rss.list", {})]


def test_missing_token_is_401(live: Live) -> None:
    reply = request(
        live.port,
        "POST",
        "/api/call",
        body=b'{"method": "capabilities"}',
    )
    assert reply.status == 401
    assert reply.json() == {"error": {"code": "internal", "message": "unauthorized"}}
    assert live.core.calls == []


def test_wrong_token_is_401(live: Live) -> None:
    assert _post(live, {"method": "x"}, {"X-Tunedeck-Token": "nope"}) == 401


def test_token_in_query_is_not_enough_for_api(live: Live) -> None:
    reply = request(
        live.port, "POST", f"/api/call?token={TOKEN}", body=b'{"method": "x"}'
    )
    assert reply.status == 401


def test_bad_json_is_400(live: Live) -> None:
    reply = request(live.port, "POST", "/api/call", headers=AUTH, body=b"{nope")
    assert reply.status == 400
    assert reply.json()["error"]["code"] == "bad_params"


def test_non_object_payload_is_400(live: Live) -> None:
    assert _post(live, ["capabilities"]) == 400


def test_missing_method_is_400(live: Live) -> None:
    assert _post(live, {"params": {}}) == 400


def test_non_object_params_is_400(live: Live) -> None:
    assert _post(live, {"method": "x", "params": [1]}) == 400


def test_bad_content_length_is_400(live: Live) -> None:
    for length in ("abc", "-1"):
        reply = request(
            live.port,
            "POST",
            "/api/call",
            headers={**AUTH, "Content-Length": length},
            body=b"",
            skip_length=True,
        )
        assert reply.status == 400, length


def test_oversized_body_is_413(live: Live) -> None:
    reply = request(
        live.port,
        "POST",
        "/api/call",
        headers={**AUTH, "Content-Length": str(2 * 1024 * 1024)},
        body=b"",
        skip_length=True,
    )
    assert reply.status == 413


def test_core_error_is_500_with_message(live: Live) -> None:
    live.core.fail = True
    reply = request(
        live.port, "POST", "/api/call", headers=AUTH, body=b'{"method": "x"}'
    )
    assert reply.status == 500
    assert reply.json() == {
        "error": {"code": "internal", "message": "RuntimeError: core exploded"}
    }


def test_post_elsewhere_is_404(live: Live) -> None:
    assert request(live.port, "POST", "/media", headers=AUTH, body=b"").status == 404


def test_get_api_is_405(live: Live) -> None:
    reply = request(live.port, "GET", "/api/call", headers=AUTH)
    assert reply.status == 405
