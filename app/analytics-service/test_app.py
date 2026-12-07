import json
import os
from unittest.mock import MagicMock

os.environ["TESTING"] = "true"
os.environ["AWS_REGION"] = "us-east-2"
os.environ["AWS_SQS_URL"] = "https://sqs.us-east-2.amazonaws.com/000000000000/togglemaster-events"
os.environ["AWS_DYNAMODB_TABLE"] = "ToggleMasterAnalytics"

import app as analytics_app  # noqa: E402


def test_health_returns_ok():
    client = analytics_app.app.test_client()
    response = client.get("/health")
    assert response.status_code == 200
    assert response.get_json() == {"status": "ok"}


def test_process_message_persists_and_deletes():
    analytics_app.dynamodb_client = MagicMock()
    analytics_app.sqs_client = MagicMock()
    analytics_app.DYNAMODB_TABLE_NAME = "ToggleMasterAnalytics"
    analytics_app.SQS_QUEUE_URL = "https://sqs.us-east-2.amazonaws.com/000000000000/togglemaster-events"

    message = {
        "MessageId": "msg-1",
        "ReceiptHandle": "rh-1",
        "Body": json.dumps({
            "user_id": "user-123",
            "flag_name": "dark-mode",
            "result": True,
            "timestamp": "2026-12-07T00:00:00Z",
        }),
    }

    ok = analytics_app.process_message(message)

    assert ok is True
    analytics_app.dynamodb_client.put_item.assert_called_once()
    analytics_app.sqs_client.delete_message.assert_called_once_with(
        QueueUrl=analytics_app.SQS_QUEUE_URL,
        ReceiptHandle="rh-1",
    )


def test_process_message_handles_invalid_json():
    analytics_app.dynamodb_client = MagicMock()
    analytics_app.sqs_client = MagicMock()

    message = {
        "MessageId": "msg-bad",
        "ReceiptHandle": "rh-bad",
        "Body": "{invalid-json",
    }

    ok = analytics_app.process_message(message)

    assert ok is False
    analytics_app.dynamodb_client.put_item.assert_not_called()
    analytics_app.sqs_client.delete_message.assert_not_called()
