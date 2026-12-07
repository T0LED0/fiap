import os
from unittest.mock import MagicMock, patch

os.environ["TESTING"] = "true"
os.environ["AUTH_SERVICE_URL"] = "http://auth-service:80"

import app as targeting_app  # noqa: E402


def test_health_returns_ok():
    client = targeting_app.app.test_client()
    response = client.get("/health")
    assert response.status_code == 200
    assert response.get_json() == {"status": "ok"}


def test_create_rule_requires_auth_header():
    client = targeting_app.app.test_client()
    response = client.post("/rules", json={"flag_name": "dark-mode", "rules": {"type": "PERCENTAGE", "value": 50}})
    assert response.status_code == 401


@patch("app.requests.get")
def test_create_rule_requires_flag_name_and_rules(mock_get):
    mock_get.return_value = MagicMock(status_code=200)
    client = targeting_app.app.test_client()
    response = client.post(
        "/rules",
        headers={"Authorization": "Bearer valid"},
        json={"flag_name": "dark-mode"},
    )
    assert response.status_code == 400


@patch("app.requests.get")
def test_create_rule_success(mock_get):
    mock_get.return_value = MagicMock(status_code=200)
    mock_cursor = MagicMock()
    mock_cursor.fetchone.return_value = {
        "id": 1,
        "flag_name": "dark-mode",
        "is_enabled": True,
        "rules": {"type": "PERCENTAGE", "value": 100},
    }
    mock_conn = MagicMock()
    mock_conn.cursor.return_value = mock_cursor
    mock_pool = MagicMock()
    mock_pool.getconn.return_value = mock_conn

    targeting_app.pool = mock_pool
    client = targeting_app.app.test_client()
    response = client.post(
        "/rules",
        headers={"Authorization": "Bearer valid"},
        json={"flag_name": "dark-mode", "is_enabled": True, "rules": {"type": "PERCENTAGE", "value": 100}},
    )

    assert response.status_code == 201
    assert response.get_json()["flag_name"] == "dark-mode"
    mock_conn.commit.assert_called_once()
    mock_pool.putconn.assert_called_once_with(mock_conn)
