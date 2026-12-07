import os
from unittest.mock import MagicMock, patch

os.environ["TESTING"] = "true"
os.environ["AUTH_SERVICE_URL"] = "http://auth-service:80"

import app as flag_app  # noqa: E402


def test_health_returns_ok():
    client = flag_app.app.test_client()
    response = client.get("/health")
    assert response.status_code == 200
    assert response.get_json() == {"status": "ok"}


def test_create_flag_requires_auth_header():
    client = flag_app.app.test_client()
    response = client.post("/flags", json={"name": "dark-mode"})
    assert response.status_code == 401


@patch("app.requests.get")
def test_create_flag_rejects_invalid_token(mock_get):
    mock_get.return_value = MagicMock(status_code=401)
    client = flag_app.app.test_client()
    response = client.post(
        "/flags",
        headers={"Authorization": "Bearer invalid"},
        json={"name": "dark-mode"},
    )
    assert response.status_code == 401


@patch("app.requests.get")
def test_create_flag_requires_name(mock_get):
    mock_get.return_value = MagicMock(status_code=200)
    client = flag_app.app.test_client()
    response = client.post(
        "/flags",
        headers={"Authorization": "Bearer valid"},
        json={"description": "missing name"},
    )
    assert response.status_code == 400


@patch("app.requests.get")
def test_create_flag_success(mock_get):
    mock_get.return_value = MagicMock(status_code=200)
    mock_cursor = MagicMock()
    mock_cursor.fetchone.return_value = {
        "id": 1,
        "name": "dark-mode",
        "description": "Enable dark theme",
        "is_enabled": True,
    }
    mock_conn = MagicMock()
    mock_conn.cursor.return_value = mock_cursor
    mock_pool = MagicMock()
    mock_pool.getconn.return_value = mock_conn

    flag_app.pool = mock_pool
    client = flag_app.app.test_client()
    response = client.post(
        "/flags",
        headers={"Authorization": "Bearer valid"},
        json={"name": "dark-mode", "description": "Enable dark theme", "is_enabled": True},
    )

    assert response.status_code == 201
    assert response.get_json()["name"] == "dark-mode"
    mock_conn.commit.assert_called_once()
    mock_pool.putconn.assert_called_once_with(mock_conn)
