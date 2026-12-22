import sys
import json
import hashlib
import subprocess
import boto3

plan = json.loads(subprocess.check_output([
    "terraform", "show", "-json", sys.argv[1]
]))

phase = sys.argv[2]

bucket = "jeya-terminal360-itc-datalake-743737183475"

functions = {
    "jeya-terminal360-itc-stream-producer",
    "jeya-terminal360-itc-stream-consumer",
    "jeya-terminal360-itc-warehouse-loader",
    "jeya-terminal360-itc-prepare-redshift-load"
}

s3 = boto3.client("s3")
lambda_client = boto3.client("lambda")

def require(condition, message):
    if not condition:
        raise SystemExit(message)

def unknown(value):
    if isinstance(value, dict):
        return any(unknown(v) for v in value.values())
    if isinstance(value, list):
        return any(unknown(v) for v in value)
    return value is True

count = 0

for resource in plan.get("resource_changes", []):

    if resource.get("mode") != "managed":
        continue

    change = resource["change"]

    if change["actions"] == ["no-op"]:
        continue

    address = resource["address"]

    require(
        change["actions"] == ["update"],
        "Blocked unexpected operation: " + address
    )

    before = change["before"]
    after = change["after"]

    changed = {
        key for key in before.keys() | after.keys()
        if before.get(key) != after.get(key)
    }

    changed |= {
        key for key, value in change.get(
            "after_unknown", {}
        ).items() if unknown(value)
    }

    if resource["type"] == "aws_s3_object":

        require(
            before["bucket"] == after["bucket"] == bucket,
            "Blocked unexpected bucket"
        )

        key = before["key"]

        require(
            key == after["key"]
            and key.startswith(("scripts/", "bootstrap/sql/")),
            "Blocked unexpected S3 object"
        )

        require(
            changed <= {"source_hash", "version_id", "etag"},
            "Blocked non-code S3 change: " + address
        )

        if phase in {"before", "after"}:

            obj = s3.get_object(Bucket=bucket, Key=key)

            actual = hashlib.md5(
                obj["Body"].read()
            ).hexdigest()

            expected = before if phase == "before" else after

            require(
                actual == expected["source_hash"],
                "S3 verification failed: " + key
            )

            if phase == "before" and before.get("version_id"):

                require(
                    obj.get("VersionId") == before["version_id"],
                    "Unexpected S3 version: " + key
                )

    elif resource["type"] == "aws_lambda_function":

        name = before["function_name"]

        require(
            name == after["function_name"] and name in functions,
            "Blocked unexpected Lambda"
        )

        require(
            changed <= {
                "source_code_hash",
                "last_modified",
                "code_sha256"
            },
            "Blocked non-code Lambda change: " + address
        )

        if phase in {"before", "after"}:

            live = lambda_client.get_function_configuration(
                FunctionName=name
            )

            expected = before if phase == "before" else after

            require(
                live["CodeSha256"] == expected["source_code_hash"],
                "Lambda verification failed: " + name
            )

    else:

        raise SystemExit(
            "Unexpected infrastructure change: " + address
        )

    count += 1

    print(phase, address, "PASS")

print("Verified code updates:", count)
