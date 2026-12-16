from fastapi.testclient import TestClient

AUTH_HEADERS = {"Authorization": "Bearer test-secret-key"}


def test_mcp_initialize_and_list_tools(client: TestClient) -> None:
    init = client.post(
        "/mcp",
        headers=AUTH_HEADERS,
        json={"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}},
    )
    assert init.status_code == 200
    assert init.json()["result"]["serverInfo"]["name"] == "lektor"

    tools = client.post(
        "/mcp",
        headers=AUTH_HEADERS,
        json={"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
    )
    assert tools.status_code == 200
    tool_list = tools.json()["result"]["tools"]
    tool_names = [t["name"] for t in tool_list]
    assert set(tool_names) == {
        "lektor_rewrite",
        "lektor_list_modes",
        "lektor_list_providers",
        "lektor_list_languages",
    }
    rewrite_tool = next(t for t in tool_list if t["name"] == "lektor_rewrite")
    props = rewrite_tool["inputSchema"]["properties"]
    assert "explain" in props
    assert "instruction" in props
    assert "protected_terms" in props
    assert "language_pair" in props

    langs_res = client.post(
        "/mcp",
        headers=AUTH_HEADERS,
        json={
            "jsonrpc": "2.0",
            "id": 9,
            "method": "tools/call",
            "params": {"name": "lektor_list_languages", "arguments": {}},
        },
    )
    assert langs_res.status_code == 200
    langs = langs_res.json()["result"]["structuredContent"]["items"]
    assert len(langs) == 10
    assert any(item["code"] == "fr" and item["deepl_supports_formality"] is True for item in langs)


def test_mcp_call_lektor_rewrite_german_with_gemini(client: TestClient) -> None:
    res = client.post(
        "/mcp",
        headers=AUTH_HEADERS,
        json={
            "jsonrpc": "2.0",
            "id": 3,
            "method": "tools/call",
            "params": {
                "name": "lektor_rewrite",
                "arguments": {
                    "text": "Ich bin gestern in laden gegangen.",
                    "mode": "fix_grammar",
                    "language": "de",
                    "provider": "gemini",
                },
            },
        },
    )
    assert res.status_code == 200
    body = res.json()["result"]
    assert body["isError"] is False
    assert "Milch gekauft" in body["content"][0]["text"]
    assert body["structuredContent"]["provider"] == "gemini"


def test_mcp_requires_auth(client: TestClient) -> None:
    res = client.post(
        "/mcp",
        json={"jsonrpc": "2.0", "id": 1, "method": "tools/list", "params": {}},
    )
    assert res.status_code == 401
