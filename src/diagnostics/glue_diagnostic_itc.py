import sys
import boto3
from awsglue.utils import getResolvedOptions
from botocore.config import Config
from botocore.exceptions import ClientError

args = getResolvedOptions(
    sys.argv,
    ["region", "bucket", "connection", "secret"]
)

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
        return True
    except ClientError as error:
        code = error.response["Error"]["Code"]
        print(f"FAIL: {name} - {code}", flush=True)
        return False
    except Exception as error:
        print(f"FAIL: {name} - {type(error).__name__}", flush=True)
        return False

print("===== TERMINAL360 AWS DIAGNOSTICS =====", flush=True)

s3 = boto3.client("s3", region_name=args["region"], config=config)
glue = boto3.client("glue", region_name=args["region"], config=config)
secrets = boto3.client("secretsmanager", region_name=args["region"], config=config)

results = [
    run_test(
        "S3 ListBucket",
        lambda: s3.list_objects_v2(
            Bucket=args["bucket"], MaxKeys=1
        )
    ),
    run_test(
        "Glue GetConnection",
        lambda: glue.get_connection(
            Name=args["connection"], HidePassword=True
        )
    ),
    run_test(
        "Secrets Manager GetSecretValue",
        lambda: secrets.get_secret_value(
            SecretId=args["secret"]
        )
    )
]

print(f"RESULT: {sum(results)}/{len(results)} tests passed", flush=True)

if not all(results):
    raise RuntimeError("One or more diagnostic tests failed")

print("===== DIAGNOSTICS COMPLETE =====", flush=True)
