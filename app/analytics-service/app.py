import json
import logging
import os
import sys
import threading
import time
import uuid

import boto3
from botocore.exceptions import ClientError, NoCredentialsError
from dotenv import load_dotenv
from flask import Flask, jsonify

logging.basicConfig(level=logging.INFO, format="%(asctime)s - %(levelname)s - %(message)s")
log = logging.getLogger(__name__)

load_dotenv()

AWS_REGION = os.getenv("AWS_REGION")
SQS_QUEUE_URL = os.getenv("AWS_SQS_URL")
DYNAMODB_TABLE_NAME = os.getenv("AWS_DYNAMODB_TABLE")

sqs_client = None
dynamodb_client = None


def init_aws_clients():
    """Inicializa os clientes Boto3 para SQS e DynamoDB."""
    global sqs_client, dynamodb_client
    if not all([AWS_REGION, SQS_QUEUE_URL, DYNAMODB_TABLE_NAME]):
        log.critical("Erro: AWS_REGION, AWS_SQS_URL, e AWS_DYNAMODB_TABLE devem ser definidos.")
        sys.exit(1)

    try:
        session = boto3.Session(region_name=AWS_REGION)
        dynamo_endpoint = os.getenv("DYNAMODB_ENDPOINT_URL") or os.getenv("AWS_ENDPOINT_URL")
        sqs_endpoint = os.getenv("SQS_ENDPOINT_URL") or os.getenv("AWS_ENDPOINT_URL")

        sqs_client = session.client("sqs", endpoint_url=sqs_endpoint)
        dynamodb_client = session.client("dynamodb", endpoint_url=dynamo_endpoint)
        log.info(
            "Clientes Boto3 inicializados na região %s (DynamoDB: %s, SQS: %s)",
            AWS_REGION,
            dynamo_endpoint or "AWS",
            sqs_endpoint or "AWS",
        )
    except NoCredentialsError:
        log.critical("Credenciais da AWS não encontradas. Verifique seu ambiente.")
        sys.exit(1)
    except Exception as exc:
        log.critical("Erro ao inicializar o Boto3: %s", exc)
        sys.exit(1)


def ensure_dynamodb_table():
    """Garante que a tabela exista em emuladores locais."""
    try:
        dynamodb_client.describe_table(TableName=DYNAMODB_TABLE_NAME)
        log.info("Tabela DynamoDB '%s' pronta e disponível.", DYNAMODB_TABLE_NAME)
    except Exception as exc:
        log.info("Tabela '%s' não encontrada (%s). Tentando inicializar...", DYNAMODB_TABLE_NAME, exc)
        try:
            dynamodb_client.create_table(
                TableName=DYNAMODB_TABLE_NAME,
                AttributeDefinitions=[{"AttributeName": "event_id", "AttributeType": "S"}],
                KeySchema=[{"AttributeName": "event_id", "KeyType": "HASH"}],
                BillingMode="PAY_PER_REQUEST",
            )
            log.info("Tabela DynamoDB '%s' criada com sucesso.", DYNAMODB_TABLE_NAME)
        except Exception as create_err:
            log.warning("Aviso: Não foi possível criar tabela automaticamente: %s", create_err)


def ensure_sqs_queue():
    """Garante que a fila SQS exista em ambientes locais."""
    try:
        queue_name = SQS_QUEUE_URL.rstrip("/").split("/")[-1]
        sqs_client.create_queue(QueueName=queue_name)
        log.info("Fila SQS '%s' verificada/pronta.", queue_name)
    except Exception as exc:
        log.warning("Aviso ao verificar/criar fila SQS: %s", exc)


def process_message(message):
    """Processa uma única mensagem SQS e persiste no DynamoDB."""
    try:
        log.info("Processando mensagem ID: %s", message["MessageId"])
        body = json.loads(message["Body"])

        event_id = str(uuid.uuid4())
        item = {
            "event_id": {"S": event_id},
            "user_id": {"S": body["user_id"]},
            "flag_name": {"S": body["flag_name"]},
            "result": {"BOOL": body["result"]},
            "timestamp": {"S": body["timestamp"]},
        }

        dynamodb_client.put_item(
            TableName=DYNAMODB_TABLE_NAME,
            Item=item,
        )
        log.info("Evento %s (Flag: %s) salvo no DynamoDB.", event_id, body["flag_name"])

        sqs_client.delete_message(
            QueueUrl=SQS_QUEUE_URL,
            ReceiptHandle=message["ReceiptHandle"],
        )
        return True
    except json.JSONDecodeError:
        log.error("Erro ao decodificar JSON da mensagem ID: %s", message["MessageId"])
        return False
    except ClientError as exc:
        log.error("Erro do Boto3 ao processar %s: %s", message["MessageId"], exc)
        return False
    except Exception as exc:
        log.error("Erro inesperado ao processar %s: %s", message["MessageId"], exc)
        return False


def sqs_worker_loop():
    """Loop principal do worker que consome a fila SQS."""
    log.info("Iniciando o worker SQS...")
    while True:
        try:
            response = sqs_client.receive_message(
                QueueUrl=SQS_QUEUE_URL,
                MaxNumberOfMessages=10,
                WaitTimeSeconds=20,
            )

            messages = response.get("Messages", [])
            if not messages:
                continue

            log.info("Recebidas %d mensagens.", len(messages))
            for message in messages:
                process_message(message)

        except ClientError as exc:
            log.error("Erro do Boto3 no loop principal do SQS: %s", exc)
            time.sleep(10)
        except Exception as exc:
            log.error("Erro inesperado no loop principal do SQS: %s", exc)
            time.sleep(10)


app = Flask(__name__)


@app.after_request
def add_security_headers(response):
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Content-Security-Policy"] = (
        "default-src 'none'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
    )
    response.headers["Cache-Control"] = "no-store"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Permissions-Policy"] = "geolocation=(), microphone=(), camera=()"
    return response


@app.route("/health")
def health():
    return jsonify({"status": "ok"})


def start_worker():
    """Inicializa clientes AWS, garante recursos e inicia o worker SQS."""
    init_aws_clients()
    ensure_dynamodb_table()
    ensure_sqs_queue()
    worker_thread = threading.Thread(target=sqs_worker_loop, daemon=True)
    worker_thread.start()


if os.getenv("TESTING", "").lower() != "true":
    start_worker()


if __name__ == "__main__":
    host = os.getenv("HOST", "127.0.0.1")
    port = int(os.getenv("PORT", "8005"))
    app.run(host=host, port=port, debug=False)
