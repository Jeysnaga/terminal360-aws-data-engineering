import sys
from pyspark.context import SparkContext
from awsglue.context import GlueContext
from awsglue.utils import getResolvedOptions

args = getResolvedOptions(sys.argv, ["connection_name"])

sc = SparkContext.getOrCreate()
glue_context = GlueContext(sc)

print("===== TERMINAL360 JDBC TEST =====", flush=True)

source = glue_context.create_dynamic_frame.from_options(
    connection_type="postgresql",
    connection_options={
        "useConnectionProperties": "true",
        "connectionName": args["connection_name"],
        "dbtable": "public.terminal360_dim_customer",
        "sampleQuery": (
            "SELECT customer_id, customer_name "
            "FROM public.terminal360_dim_customer LIMIT 5"
        )
    }
)

df = source.toDF()

df.printSchema()

row_count = df.count()

print(f"ROWS EXTRACTED: {row_count}", flush=True)

if row_count != 5:
    raise RuntimeError("Unexpected number of records")

print("PASS: Private PostgreSQL JDBC connection", flush=True)
print("===== JDBC TEST COMPLETE =====", flush=True)
