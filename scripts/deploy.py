"""Explicit, account-guarded data-plane bootstrap and smoke-test commands."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import time
import uuid
import boto3

ROOT = Path(__file__).resolve().parents[1]
TF = ROOT / "infrastructure/terraform-itc"
ACCOUNT = "743737183475"
REGION = "eu-west-2"
def wait(fn, field, succeeded, failed, seconds):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        result = fn()
        status = result[field]
        print(status, flush=True)
        if status in succeeded:
            return result
        if status in failed:
            raise RuntimeError("Operation failed; inspect AWS console/logs before retry.")
        time.sleep(15)
    raise TimeoutError("Still running or unknown; inspect AWS before retrying.")
def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("stage", choices=["source","warehouse","full","smoke","reporting-user"])
    parser.add_argument("--profile", default=os.environ.get("AWS_PROFILE"))
    parser.add_argument("--confirm", action="store_true")
    args = parser.parse_args()
    if not args.confirm:
        parser.error("Explicit --confirm required; this operation uses AWS resources.")
    session = boto3.Session(profile_name=args.profile,region_name=REGION)
    if session.client("sts").get_caller_identity()["Account"] != ACCOUNT:
        raise RuntimeError("Wrong AWS account.")
    conf = json.loads(subprocess.check_output(["terraform", f"-chdir={TF}", "output", "-json", "deployment"], text=True))
    if conf["bucket"] != f"jeya-terminal360-itc-datalake-{ACCOUNT}":
        raise RuntimeError("Unexpected Terraform output")
    s3 = session.client("s3")
    glue = session.client("glue")
    def job(name, arguments=None):
        if not name:
            raise RuntimeError("Job not provisioned")
        run_id = glue.start_job_run(JobName=name, Arguments=arguments or {})["JobRunId"]
        print("Glue run", name, run_id, flush=True)
        wait(lambda: glue.get_job_run(JobName=name, RunId=run_id)["JobRun"],"JobRunState",
             {"SUCCEEDED"},{"FAILED","TIMEOUT","STOPPED","ERROR","EXPIRED"},1800)
        return run_id
    api = session.client("redshift-data")
    def redshift(sqls):
        secret = session.client("redshift-serverless").get_namespace(namespaceName=conf["redshift_namespace"])["namespace"]["adminPasswordSecretArn"]
        sid = api.batch_execute_statement(WorkgroupName=conf["workgroup"], Database=conf["database"],
                SecretArn=secret, Sqls=sqls, ClientToken=str(uuid.uuid4()))["Id"]
        print("Redshift statement:", sid, flush=True)
        return wait(lambda:api.describe_statement(Id=sid),"Status",{"FINISHED"},{"FAILED","ABORTED"},900)
    if args.stage == "source":
        if not conf["bootstrap_job"]:
            raise RuntimeError("Enable source bootstrap in Terraform first")
        sources = ["dim_terminal","dim_customer","dim_product","dim_date","dim_tank","fact_product_movements",
                   "fact_electricity","fact_solar","fact_finance","fact_tank_occupancy","fact_reported_throughput"]
        files = [ROOT/"data/source"/f"{n}.csv" for n in sources]
        for path in files:
            if not path.is_file():
                raise FileNotFoundError(path)
        for path in files:
            s3.upload_file(str(path),conf["bucket"],"bootstrap/input/"+path.name)
        job(conf["bootstrap_job"])
        job(conf["jdbc_job"])
    elif args.stage == "warehouse":
        ddl = (ROOT/"sql/warehouse/01_create_gold_tables.sql").read_text()
        # One-time user creation, then least privilege; don't grant DELETE even temporarily.
        role = "IAMR:" + conf["warehouse_loader_role_name"]
        names = ", ".join("gold."+n for n in ["gold_monthly_movements","gold_monthly_reported_throughput",
                        "gold_monthly_finance","gold_monthly_energy","gold_monthly_occupancy"])
        sqls = [s.strip() for s in ddl.split(";") if s.strip()]
        sqls += [f'CREATE USER "{role}" PASSWORD DISABLE NOCREATEDB NOCREATEUSER',
                 f'GRANT USAGE ON SCHEMA gold TO "{role}"',
                 f'GRANT SELECT, INSERT, UPDATE ON TABLE {names} TO "{role}"',
                 f'GRANT TEMP ON DATABASE {conf["database"]} TO "{role}"',
                 'REVOKE ASSUMEROLE ON ALL FROM PUBLIC FOR ALL',
                 f'GRANT ASSUMEROLE ON \'{conf["redshift_copy_role_arn"]}\' TO "{role}" FOR COPY']
        redshift(sqls)
    elif args.stage == "full":
        # Initial full load once; if any manifest exists, stop for manual recovery.
        if s3.list_objects_v2(Bucket=conf["bucket"],Prefix="audit/bronze/run_id=",MaxKeys=1).get("KeyCount"):
            raise RuntimeError("Bronze manifests already exist. Inspect before any new full load.")
        run_id=job(conf["full_job"])
        key=f"audit/bronze/run_id={run_id}/manifest.json"
        manifest=json.loads(s3.get_object(Bucket=conf["bucket"],Key=key)["Body"].read())
        if manifest["status"] != "SUCCESS" or len(manifest["tables"]) != 11:
            raise RuntimeError("Invalid full-load manifest")
        print("Full load rows:", manifest["total_rows"])
        job(conf["watermark_job"], {"--manifest_key":key})
    elif args.stage == "reporting-user":
        # Explicit one-time setup. Password never goes through Terraform, console, or files.
        import secrets
        sm = session.client("secretsmanager")
        name="jeya-terminal360-itc/quicksight-redshift"
        try:
            sm.describe_secret(SecretId=name)
        except sm.exceptions.ResourceNotFoundException:
            pass
        else:
            raise RuntimeError("Reporting secret exists; no automatic rotation.")
        password=secrets.token_urlsafe(36)+"aA1!"
        redshift([f"CREATE USER terminal360_bi PASSWORD '{password}' NOCREATEDB NOCREATEUSER",
                  "GRANT USAGE ON SCHEMA gold TO terminal360_bi",
                  "GRANT SELECT ON ALL TABLES IN SCHEMA gold TO terminal360_bi"])
        arn=sm.create_secret(Name=name,SecretString=json.dumps({"username":"terminal360_bi","password":password}))["ARN"]
        print("Reporting secret ARN:",arn)
    else:
        sf=session.client("stepfunctions")
        arn=sf.start_execution(stateMachineArn=conf["state_machine_arn"],input="{}")["executionArn"]
        print("Execution:",arn,flush=True)
        result=wait(lambda:sf.describe_execution(executionArn=arn),"status",{"SUCCEEDED"},
                    {"FAILED","TIMED_OUT","ABORTED"},7500)
        output=json.loads(result["output"])
        expected=output["warehouse_manifest"]["Payload"]
        if expected["table_count"] != 5:
            raise RuntimeError("Expected five warehouse marts")
        print("Validated warehouse rows:",expected["total_expected_rows"])
        lock=session.client("dynamodb").get_item(TableName="jeya-terminal360-itc-pipeline-lock",Key={"lock_name":{"S":"terminal360-batch"}},ConsistentRead=True)
        if "Item" in lock:
            raise RuntimeError("Pipeline lock not empty after success; inspect concurrent runs.")
if __name__ == "__main__":
    main()
