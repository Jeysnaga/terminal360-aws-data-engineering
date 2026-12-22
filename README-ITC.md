# Terminal360 — ITC migration and CI/CD

Target: ITC account **743737183475**, London **eu-west-2**, new resource prefix **jeya-terminal360-itc**.
This is a new deployment, not a state migration. No AWS actions were performed during package creation.

## Included
- Modular Terraform root: batch_platform (preserves the existing connected batch resources and ten original nested modules), streaming, schedule and quicksight. Separate state-bootstrap root for versioned encrypted S3 state with native S3 locking.
- Original ETL Python/PySpark and SQL, RDS certificate; new private initial source bootstrap job, ITC-specific SQL permission copies, Kinesis producer/consumer, failure queue, simulated SNS alerts, Athena catalog/workgroup and example operational queries.
- Optional private QuickSight Redshift connection and five direct-query datasets. Create dashboard visuals in the console; streaming remains separate in Athena, not merged with historical Gold.
- Jenkinsfile with tests, account check, validate, plan, destructive-change guard, approval, apply and optional actual batch smoke test. No Jenkins server, GitHub repo, webhook or QuickSight subscription is created automatically.

## 0. Extract and prepare

Extract into a **new** folder (do not overwrite your personal project). Copy only authorised anonymised CSVs to data/source. The uploads did not contain business data or vendor wheels; the download script retrieves the two pinned Linux Glue wheels. Do not copy .env, state, saved plans, credentials or old provider binaries. Never commit data or secrets; merge .gitignore.terminal360-itc into .gitignore before Git init. Original personal SQL files are retained for reference; do not run old cleanup scripts. All commands below are from the extracted Terminal360 root; use Windows PowerShell. 

    aws sso login --profile aws-data-engineering-jeya
    $env:AWS_PROFILE = "aws-data-engineering-jeya"
    $env:AWS_DEFAULT_REGION = "eu-west-2"
    $env:TF_VAR_aws_profile = "aws-data-engineering-jeya"
    $account = aws sts get-caller-identity --query Account --output text
    if ($account -ne "743737183475") { throw "Wrong AWS account" }
    python -m pip install -r requirements-ci.txt
    python scripts/download_wheels.py
    python -m compileall -q src scripts tests
    python -m unittest discover -s tests -v
    terraform "-chdir=infrastructure/terraform-itc" fmt -recursive
    terraform "-chdir=infrastructure/state-bootstrap" fmt -recursive

Requires Terraform >=1.10, AWS CLI v2, Python and IAM permissions. Keep the first run local, review each plan, and never reuse a saved personal plan.

## 1. Remote state: one-time setup

    terraform "-chdir=infrastructure/state-bootstrap" init
    terraform "-chdir=infrastructure/state-bootstrap" validate
    terraform "-chdir=infrastructure/state-bootstrap" plan "-out=state.tfplan"

Inspect the plan for only the dedicated ITC state bucket and its controls. If it exists already, stop and resolve ownership/state before importing. After approval:

    terraform "-chdir=infrastructure/state-bootstrap" apply "state.tfplan"

Keep the tiny local bootstrap state in an approved private backup. The ITC platform uses its own S3 backend; both backend and provider pin account 743737183475. No state from the personal deployment is copied.

## 2. First ITC infrastructure deployment

    $env:TF_VAR_enable_source_bootstrap = "true"
    # Optional: set approved notification email; if omitted no subscription is created.
    # $env:TF_VAR_pipeline_notification_email = "YOUR_EMAIL"
    terraform "-chdir=infrastructure/terraform-itc" init
    terraform "-chdir=infrastructure/terraform-itc" validate
    terraform "-chdir=infrastructure/terraform-itc" plan "-out=itc.tfplan"

Review IAM, account, resource names and costs. Expect creates, not deletions. Only apply after approval:

    terraform "-chdir=infrastructure/terraform-itc" apply "itc.tfplan"
    terraform "-chdir=infrastructure/terraform-itc" output deployment

Source bootstrap is explicitly enabled for initial source setup. Other optional modules and all schedules are disabled by default. Private RDS and Redshift and previous 4 RPU configuration retained. Monthly compute limit defaults to 100 RPU-hours (configurable, not a guarantee on total spend); all other service costs remain. Check ITC policy and account quota. Confirm SNS email if used.

## 3. One-time data plane initialization

Copy the eleven authorised input CSVs from the existing data/source folder. The scripts verify these are present before upload. Source bootstrap uses private Glue networking, retrieves admin secret only in the temporary bootstrap role, creates the restricted Glue DB login, loads data/DDL and writes that login secret without passing passwords through Terraform. Freeze source writes during the initial full load. Run sequentially:

    python scripts/deploy.py source --confirm
    python scripts/deploy.py warehouse --confirm
    python scripts/deploy.py full --confirm
    python scripts/deploy.py smoke --confirm

Each stage polls actual service status, or stops on failure. Warehouse initializes 5 tables + restricted IAMR loader (no DELETE). Full stage verifies manifest then initializes watermarks. Smoke invokes the full Step Functions workflow and checks five warehouse marts, output reconciliation and released lock. Earlier personal counts (62,274 source rows and 3,299 Gold rows) are reference only; compare actual data and quality decisions.

If any stage fails, inspect logs and state before rerunning; do not rerun one-time DDL blindly. The full stage refuses to run if any Bronze run manifest exists: manual operator recovery is required after a partially completed full load. Actual JDBC job is the connectivity check, rather than relying only on the Glue console test.

After initial source job completes, set TF_VAR_enable_source_bootstrap=false, plan and manually review the temporary bootstrap-only resource destruction and endpoint policy change; then apply. Keep staged CSVs private and remove according to retention policy (versioning retains historical versions). Do not remove temporary role during an active job.

## 4. Streaming (after batch validation)

    $env:TF_VAR_enable_streaming = "true"
    $env:TF_VAR_enable_stream_schedule = "false"
    terraform "-chdir=infrastructure/terraform-itc" plan "-out=stream.tfplan"
    # Review, then apply approved plan.
    terraform "-chdir=infrastructure/terraform-itc" apply "stream.tfplan"
    $deploy = terraform "-chdir=infrastructure/terraform-itc" output -json deployment | ConvertFrom-Json
    aws lambda invoke --function-name $deploy.producer_name --profile $env:AWS_PROFILE --region eu-west-2 "$env:TEMP/terminal360-stream-result.json"
    Get-Content "$env:TEMP/terminal360-stream-result.json"
    aws s3 ls "s3://$($deploy.bucket)/streaming/events/" --recursive --profile $env:AWS_PROFILE --region eu-west-2

Wait for mapping to be active; invoke several times, validate consumer logs, events and simulated notifications. Athena operational queries: sql/streaming/01_operational_metrics.sql, workgroup jeya-terminal360-itc-streaming. Querying requires approved IAM permissions. Synthetic product movements, tank occupancy and energy readings are deliberately separate from real historical data. Stable conditional S3 keys deduplicate event files; SNS alerts are at-least-once and can repeat. The SQS failure destination carries failure metadata, not necessarily full record data; inspect/replay before Kinesis retention expires. Automatic replay is not implemented. Kinesis charges for provisioned shards even when idle. Enable stream schedule only after validation, by setting TF_VAR_enable_stream_schedule=true and applying a reviewed plan. Batch schedule is hourly and remains independently disabled until safe.

## 5. QuickSight reporting

First ensure QuickSight Enterprise account/subscription and authorised user exist in London. Confirm pricing and permissions with ITC. After successful Redshift load:

    python scripts/deploy.py reporting-user --confirm
    aws quicksight list-users --aws-account-id 743737183475 --namespace default --profile $env:AWS_PROFILE --region eu-west-2 --query "UserList[].Arn"

The reporting user script creates a separate read-only user (no admin account credential), and stores password in a new Secrets Manager secret. If the SQL succeeds but secret creation fails, stop for manual repair. Configure the QuickSight service role to read this specific secret in the authorised QuickSight security settings. Set TF_VAR_quicksight_secret_arn to the returned ARN, TF_VAR_quicksight_principal_arn to authorised QuickSight user/group ARN, and TF_VAR_enable_quicksight=true. Review plan before applying; private VPC connection and Gold datasets are opt-in. Direct-query reads incur Redshift compute. Create visuals in QuickSight console: operations (movement and reported throughput separately), finance (separate metrics), energy, occupancy (weighted occupied/capacity, not summed occupancy percentages), plus quality status filter. Streaming operational metrics are currently queried through Athena; a separate Athena dashboard connection or future streaming Redshift integration is a follow-up, not implemented as a historical merge.

## 6. Jenkins CI/CD

Create an approved private GitHub repository and a Jenkins Pipeline from SCM (trusted main branch only). Do not push source CSVs, credentials, state, plan files or .env. Merge ignore rules, format Terraform and commit source. Use a dedicated **Linux** Jenkins agent label terminal360-itc with Python/venv, AWS CLI, Terraform and Git. Configure approved short-lived ITC deployment role credentials on the agent, not personal SSO or static AWS keys. Role requires backend state and lock access, reviewed service provisioning privileges and narrowly scoped PassRole; ITC admins to approve. Isolate untrusted PR validation from all cloud credentials because Jenkinsfiles are executable code. Set TF_VAR values via secured job environment as required. Set DEPLOY=false for plan only; set DEPLOY=true and review approval for apply. Deletions and replacements are refused by CI (intentional bootstrap cleanup uses reviewed local apply). SMOKE=true only after source, full load, watermark and Redshift schema initialize. Jenkins SCM webhook/polling is configured separately, based on approved infrastructure. Jenkins status and pipeline SNS are separate reporting mechanisms.

## 7. Failure & concurrency

Disable schedules before maintenance. The DynamoDB lock intentionally remains on failure/timeouts/aborts. Verify lock owner execution history and that all Glue and Redshift operations reached terminal states before an authorised operator clears it with an owner-conditional delete. Cancellation alone is not proof of termination. No automatic expiry. Manually started Glue/Lambda jobs bypass the state-machine concurrency lock; avoid concurrent writes. Verify actual changed-data behavior and rollback before enabling batch scheduling. Never destroy personal resources until the new ITC deployment is validated.

## Validation and limitations

Terraform executable/provider init, AWS credentials and Jenkins were not available in the authoring environment. Python syntax, pure streaming validation tests (SDK modules stubbed locally) and bootstrap COPY script parsing were checked. Run fmt, init, validate, plan and approved runtime tests locally. The new modules are not deployed or AWS runtime-tested. Existing Glue scripts, Gold aggregation and loader logic are preserved; the new bootstrap and additions require acceptance testing. No prepared state files, plans, provider binaries, credentials or actual data are included.

References:
- https://developer.hashicorp.com/terraform/language/backend/s3
- https://docs.aws.amazon.com/quick/latest/userguide/creating-vpc-connection-with-aws-cli.html
- https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/quicksight_data_set
- https://aws.amazon.com/kinesis/data-streams/pricing/
