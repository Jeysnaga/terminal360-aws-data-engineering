import boto3
from botocore.config import Config
from botocore.exceptions import ClientError

REGION = "eu-west-2"
BUCKET = "jeya-terminal360-datalake-743737183475"
CONNECTION = "jeya-terminal360-postgresql-connection"
SECRET = "jeya-terminal360/glue-postgresql"

config = Config(
    connect_timeout=5,
    read_timeout=5,
    retries={"total_max_attempts": 1}
)

def run_test(name, operation):
    print(f"TESTING: {name}", flush=True)
    try:
        operation()
        print(f"PASS: {name}", flush=True)
    except ClientError as error:
        code = error.response["Error"]["Code"]
        print(f"FAIL: {name} - {code}", flush=True)
    except Exception as error:
        print(
            f"FAIL: {name} - {type(error).__name__}",
            flush=True
        )

print("===== TERMINAL360 VPC DIAGNOSTICS =====", flush=True)

s3 = boto3.client("s3", region_name=REGION, config=config)
glue = boto3.client("glue", region_name=REGION, config=config)
secrets = boto3.client("secretsmanager", region_name=REGION, config=config)

run_test(
    "S3 ListBucket",
    lambda: s3.list_objects_v2(Bucket=BUCKET, MaxKeys=1)
)

run_test(
    "Glue GetConnection",
    lambda: glue.get_connection(Name=CONNECTION, HidePassword=True)
)

run_test(
    "Secrets Manager GetSecretValue",
    lambda: secrets.get_secret_value(SecretId=SECRET)
)

print("===== DIAGNOSTICS COMPLETE =====", flush=True)
